// Command keeper-supervisor is PID 1 of the keeper-services image. It replaces upstream's s6-overlay and its
// bash run scripts: it runs the database migration to completion, then keeps api, cron, worker and web
// running (restarting one that exits after a second, like s6) and stops them all on SIGTERM/SIGINT.
package main

import (
	"fmt"
	"os"
	"os/exec"
	"os/signal"
	"sync"
	"syscall"
	"time"
)

const bun = "/usr/local/bin/bun"

type service struct {
	name string
	dir  string
	args []string
	env  map[string]string // defaults, applied only when the variable is not already set
}

var services = []service{
	{"api", "/app", []string{"run", "services/api/dist/index.js"}, map[string]string{"DATABASE_POOL_MAX": "10"}},
	{"cron", "/app", []string{"run", "services/cron/dist/index.js"}, map[string]string{"DATABASE_POOL_MAX": "12", "CRON_FLUSH_POOL_MAX": "8"}},
	{"worker", "/app", []string{"run", "services/worker/dist/index.js"}, map[string]string{"DATABASE_POOL_MAX": "8"}},
	// web is started after api, as upstream orders it.
	{"web", "/app/applications/web", []string{"dist/server-entry/index.js"}, map[string]string{"HOSTNAME": "0.0.0.0", "PORT": "3000"}},
}

var (
	mu       sync.Mutex
	stopping bool
	running  = map[*exec.Cmd]bool{}
)

func logf(format string, a ...any) {
	fmt.Fprintf(os.Stderr, "keeper-supervisor: "+format+"\n", a...)
}

func command(dir string, args []string, defaults map[string]string) *exec.Cmd {
	cmd := exec.Command(bun, args...)
	cmd.Dir = dir
	cmd.Stdout, cmd.Stderr = os.Stdout, os.Stderr
	cmd.Env = os.Environ()
	if _, ok := os.LookupEnv("COMMIT_SHA"); !ok {
		// Upstream bakes COMMIT_SHA in as an ENV and the services refuse to start without it.
		if b, err := os.ReadFile("/commit-sha"); err == nil {
			cmd.Env = append(cmd.Env, "COMMIT_SHA="+string(b))
		}
	}
	for k, v := range defaults {
		if _, ok := os.LookupEnv(k); !ok {
			cmd.Env = append(cmd.Env, k+"="+v)
		}
	}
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

	// init-db: migrations must finish before any service starts.
	if err, ran := start(command("/app", []string{"/app/packages/database/scripts/migrate.ts"}, nil)); ran && err != nil {
		if isStopping() {
			os.Exit(0)
		}
		logf("database migration failed: %v", err)
		os.Exit(1)
	}

	var wg sync.WaitGroup
	for _, s := range services {
		wg.Add(1)
		go func() {
			defer wg.Done()
			for {
				err, ran := start(command(s.dir, s.args, s.env))
				if !ran || isStopping() {
					return
				}
				logf("%s exited (%v), restarting in 1s", s.name, err)
				time.Sleep(time.Second)
			}
		}()
		if s.name == "api" {
			time.Sleep(200 * time.Millisecond)
		}
	}

	wg.Wait()
}
