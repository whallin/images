// Command paperless-supervisor is PID 1 of the paperless-ngx image. It replaces upstream's s6-overlay and its
// bash run scripts: it does the init steps (secrets from *_FILE variables, folders, wait for the database and
// Redis, system checks, migrations, superuser, search index) and then keeps the celery worker, celery beat, the
// document consumer and the granian web server running (restarting one that exits after a second, like s6).
// SIGTERM/SIGINT stops them all.
package main

import (
	"fmt"
	"net"
	"net/url"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"strings"
	"sync"
	"syscall"
	"time"
)

const (
	python = "/usr/local/bin/python3"
	srcDir = "/usr/src/paperless/src"
)

type service struct {
	name string
	args []string
}

var (
	mu       sync.Mutex
	stopping bool
	running  = map[*exec.Cmd]bool{}
)

func logf(format string, a ...any) {
	fmt.Fprintf(os.Stderr, "paperless-supervisor: "+format+"\n", a...)
}

func getenv(k, def string) string {
	if v := os.Getenv(k); v != "" {
		return v
	}
	return def
}

func command(args []string) *exec.Cmd {
	cmd := exec.Command(python, args...)
	cmd.Dir = srcDir
	cmd.Stdout, cmd.Stderr = os.Stdout, os.Stderr
	cmd.Env = os.Environ()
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

// step runs one init command to completion; a failure ends the container (upstream: S6_BEHAVIOUR_IF_STAGE2_FAILS=2).
func step(name string, args ...string) {
	logf("%s", name)
	err, ran := start(command(args))
	if !ran || (err != nil && isStopping()) {
		os.Exit(0)
	}
	if err != nil {
		logf("%s failed: %v", name, err)
		os.Exit(1)
	}
}

// fileSecrets sets PAPERLESS_<NAME> from the file named by PAPERLESS_<NAME>_FILE (init-env-file upstream).
func fileSecrets() {
	for _, kv := range os.Environ() {
		k, v, _ := strings.Cut(kv, "=")
		if !strings.HasPrefix(k, "PAPERLESS_") || !strings.HasSuffix(k, "_FILE") ||
			k == "PAPERLESS_OCR_SKIP_ARCHIVE_FILE" || k == "PAPERLESS_MODEL_FILE" {
			continue
		}
		b, err := os.ReadFile(v)
		if err != nil {
			logf("cannot read the secret in %s: %v", k, err)
			continue
		}
		if strings.HasSuffix(string(b), "\n") {
			logf("your secret %s contains a trailing newline and may not work as expected", k)
		}
		_ = os.Setenv(strings.TrimSuffix(k, "_FILE"), string(b))
		logf("%s set from %s", strings.TrimSuffix(k, "_FILE"), k)
	}
}

func folders() {
	data := getenv("PAPERLESS_DATA_DIR", "/usr/src/paperless/data")
	media := getenv("PAPERLESS_MEDIA_ROOT", "/usr/src/paperless/media")
	dirs := []string{
		"/usr/src/paperless/export", data, media,
		getenv("PAPERLESS_CONSUMPTION_DIR", "/usr/src/paperless/consume"),
		getenv("PAPERLESS_SCRATCH_DIR", "/tmp/paperless"),
		filepath.Join(data, "index"),
		filepath.Join(media, "documents/originals"),
		filepath.Join(media, "documents/thumbnails"),
	}
	uid, gid := os.Getuid(), os.Getgid()
	for _, d := range dirs {
		if err := os.MkdirAll(d, 0o755); err != nil {
			logf("WARNING: could not create %s: %v", d, err)
			continue
		}
		if syscall.Access(d, 2) != nil {
			logf("WARNING: no write permission to %s (running as %d:%d)", d, uid, gid)
		}
	}
}

// waitTCP waits up to a minute for host:port to accept connections.
func waitTCP(what, addr string) {
	logf("waiting for %s at %s", what, addr)
	deadline := time.Now().Add(60 * time.Second)
	for {
		c, err := net.DialTimeout("tcp", addr, 3*time.Second)
		if err == nil {
			_ = c.Close()
			return
		}
		if isStopping() {
			os.Exit(0)
		}
		if time.Now().After(deadline) {
			logf("unable to connect to %s at %s after 60s: %v", what, addr, err)
			os.Exit(1)
		}
		time.Sleep(time.Second)
	}
}

func waitDependencies() {
	if e := os.Getenv("PAPERLESS_DBENGINE"); e == "mariadb" || e == "mysql" {
		logf("PAPERLESS_DBENGINE=%s: the MariaDB client is not in this image (PostgreSQL and SQLite only)", e)
		os.Exit(1)
	}
	if host := os.Getenv("PAPERLESS_DBHOST"); host != "" {
		waitTCP("PostgreSQL", net.JoinHostPort(host, getenv("PAPERLESS_DBPORT", "5432")))
	}
	if u, err := url.Parse(getenv("PAPERLESS_REDIS", "redis://localhost:6379")); err == nil && u.Hostname() != "" {
		port := u.Port()
		if port == "" {
			port = "6379"
		}
		waitTCP("Redis", net.JoinHostPort(u.Hostname(), port))
	}
}

func services() []service {
	// Same arguments as upstream's s6 run scripts; the system checks ran once in init.
	host := getenv("GRANIAN_HOST", getenv("PAPERLESS_BIND_ADDR", "::"))
	_ = os.Setenv("GRANIAN_HOST", host)
	_ = os.Setenv("GRANIAN_PORT", getenv("GRANIAN_PORT", getenv("PAPERLESS_PORT", "8000")))
	_ = os.Setenv("GRANIAN_WORKERS", getenv("GRANIAN_WORKERS", getenv("PAPERLESS_WEBSERVER_WORKERS", "1")))
	if p := os.Getenv("PAPERLESS_FORCE_SCRIPT_NAME"); p != "" {
		_ = os.Setenv("GRANIAN_URL_PATH_PREFIX", p)
	}
	s := []service{
		{"worker", []string{"-m", "celery", "--skip-checks", "--app", "paperless", "worker", "--loglevel", "INFO", "--without-mingle", "--without-gossip"}},
		{"scheduler", []string{"-m", "celery", "--skip-checks", "--app", "paperless", "beat", "--loglevel", "INFO"}},
	}
	if os.Getenv("PAPERLESS_CONSUMER_DISABLE") == "" {
		s = append(s, service{"consumer", []string{"manage.py", "document_consumer", "--skip-checks"}})
	} else {
		logf("consumer is disabled")
	}
	return append(s, service{"webserver", []string{"-m", "granian", "--interface", "asginl", "--ws", "--loop", "uvloop", "paperless.asgi:application"}})
}

func main() {
	grace := 8 * time.Second
	if d, err := time.ParseDuration(getenv("PAPERLESS_STOP_TIMEOUT", "8s")); err == nil {
		grace = d
	}
	sigs := make(chan os.Signal, 4)
	signal.Notify(sigs, syscall.SIGTERM, syscall.SIGINT)
	go func() {
		<-sigs
		stop()
		// A service that ignores SIGTERM must not outlive docker's stop timeout.
		time.Sleep(grace)
		mu.Lock()
		for cmd := range running {
			_ = cmd.Process.Kill()
		}
		mu.Unlock()
		os.Exit(0)
	}()

	_ = os.Setenv("PAPERLESS_SRC_DIR", srcDir)
	_ = os.Setenv("PAPERLESS_START_TIME_S", fmt.Sprint(time.Now().Unix()))
	logf("paperless-ngx container starting as %d:%d", os.Getuid(), os.Getgid())
	fileSecrets()
	folders()
	waitDependencies()
	step("checking compatibility", "manage.py", "check", "--tag", "compatibility", "paperless")
	step("applying database migrations", "manage.py", "migrate", "--skip-checks", "--no-input")
	if os.Getenv("PAPERLESS_ADMIN_USER") != "" {
		step("managing the superuser", "manage.py", "manage_superuser")
	}
	step("running Django checks", "manage.py", "check")
	step("checking the search index", "manage.py", "document_index", "reindex", "--if-needed", "--no-progress-bar")

	var wg sync.WaitGroup
	for _, s := range services() {
		wg.Add(1)
		go func() {
			defer wg.Done()
			for {
				err, ran := start(command(s.args))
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
