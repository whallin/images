// Command pricebuddy-supervisor is PID 1 of the pricebuddy image. It replaces upstream's start-app.sh,
// supervisord and cron: it runs the same start-up steps in the same order (database wait, buddy:init-db,
// caches), then keeps Apache, the queue worker and the scheduler running (restarting one that exits after
// a second, like supervisord) and stops them all on SIGTERM/SIGINT. The scheduler is `schedule:work`,
// which runs `schedule:run` at the start of every minute, as upstream's cron entry does.
package main

import (
	"fmt"
	"net"
	"os"
	"os/exec"
	"os/signal"
	"regexp"
	"sync"
	"syscall"
	"time"
)

const (
	php    = "/usr/local/bin/php"
	apache = "/usr/local/bin/apache2-foreground"
)

type service struct {
	name string
	path string
	args []string
}

var services = []service{
	{"apache", apache, nil},
	{"queue-worker", php, []string{"artisan", "queue:work"}},
	{"scheduler", php, []string{"artisan", "schedule:work"}},
}

// Run after the database is up, in upstream's order. A failed step is logged and start-up goes on, as
// start-app.sh does; buddy:init-db is handled separately because the app is unusable without it.
var warmup = [][]string{
	{"optimize:clear"},
	{"buddy:init-db"},
	{"cache:clear"},
	{"optimize"},
	{"icons:cache"},
	{"config:cache"},
	{"route:cache"},
	{"event:cache"},
	{"buddy:regenerate-price-cache"},
}

var (
	mu       sync.Mutex
	stopping bool
	running  = map[*exec.Cmd]bool{}
)

func logf(format string, a ...any) {
	fmt.Fprintf(os.Stderr, "pricebuddy-supervisor: "+format+"\n", a...)
}

func command(path string, args ...string) *exec.Cmd {
	cmd := exec.Command(path, args...)
	cmd.Dir = "/app"
	cmd.Stdout, cmd.Stderr = os.Stdout, os.Stderr
	return cmd
}

// start runs cmd and returns its wait result; it refuses to start once the supervisor is stopping.
func start(cmd *exec.Cmd) (error, bool) {
	mu.Lock()
	if stopping {
		mu.Unlock()
		return nil, false
	}
	if err := cmd.Start(); err != nil {
		mu.Unlock()
		return err, true
	}
	running[cmd] = true
	mu.Unlock()
	err := cmd.Wait()
	mu.Lock()
	delete(running, cmd)
	mu.Unlock()
	return err, true
}

func isStopping() bool {
	mu.Lock()
	defer mu.Unlock()
	return stopping
}

func stop() {
	mu.Lock()
	stopping = true
	for cmd := range running {
		_ = cmd.Process.Signal(syscall.SIGTERM)
	}
	mu.Unlock()
}

func artisan(args ...string) error {
	err, _ := start(command(php, append([]string{"artisan"}, args...)...))
	return err
}

// hasKey reports whether the app can find an APP_KEY: upstream generates one into /app/.env on first
// start, which is lost with the container unless /app/.env is mounted. A fresh key on every start would
// invalidate sessions and anything the app encrypted, so here it must be provided.
func hasKey() bool {
	if os.Getenv("APP_KEY") != "" {
		return true
	}
	b, err := os.ReadFile("/app/.env")
	return err == nil && regexp.MustCompile(`(?m)^APP_KEY=\S`).Match(b)
}

// waitDatabase blocks until DB_HOST accepts TCP connections, as start-app.sh's `nc -z` loop does.
func waitDatabase() {
	conn := os.Getenv("DB_CONNECTION")
	if conn == "sqlite" {
		return
	}
	host, port := os.Getenv("DB_HOST"), os.Getenv("DB_PORT")
	if host == "" {
		host = "database"
	}
	if port == "" {
		port = "3306"
		if conn == "pgsql" {
			port = "5432"
		}
	}
	addr := net.JoinHostPort(host, port)
	for !isStopping() {
		c, err := net.DialTimeout("tcp", addr, 2*time.Second)
		if err == nil {
			c.Close()
			return
		}
		logf("database %s unavailable - sleeping", addr)
		time.Sleep(time.Second)
	}
}

func main() {
	sigs := make(chan os.Signal, 4)
	signal.Notify(sigs, syscall.SIGTERM, syscall.SIGINT)
	go func() {
		<-sigs
		stop()
		// A service that ignores SIGTERM must not outlive docker's stop timeout.
		time.Sleep(8 * time.Second)
		mu.Lock()
		for cmd := range running {
			_ = cmd.Process.Kill()
		}
		mu.Unlock()
		os.Exit(0)
	}()

	if !hasKey() {
		logf("APP_KEY is not set: set it to a base64 key (php artisan key:generate --show) and keep it, or mount a /app/.env that holds one")
		os.Exit(1)
	}
	for _, d := range []string{"app/public", "framework/sessions", "framework/views", "framework/testing", "framework/cache/data", "logs"} {
		if err := os.MkdirAll("/app/storage/"+d, 0o775); err != nil {
			logf("cannot create /app/storage/%s (is the volume writable by uid %d?): %v", d, os.Getuid(), err)
			os.Exit(1)
		}
	}
	// The config cache from a previous start must not shadow this start's environment.
	if err := artisan("config:clear"); err != nil && !isStopping() {
		logf("config:clear failed: %v", err)
	}
	waitDatabase()
	for _, step := range warmup {
		if isStopping() {
			os.Exit(0)
		}
		if err := artisan(step...); err != nil && !isStopping() {
			logf("artisan %s failed: %v", step[0], err)
			if step[0] == "buddy:init-db" {
				os.Exit(1)
			}
		}
	}

	var wg sync.WaitGroup
	for _, s := range services {
		wg.Add(1)
		go func() {
			defer wg.Done()
			for {
				err, ran := start(command(s.path, s.args...))
				if !ran || isStopping() {
					return
				}
				logf("%s exited (%v), restarting in 1s", s.name, err)
				time.Sleep(time.Second)
			}
		}()
	}
	wg.Wait()
}
