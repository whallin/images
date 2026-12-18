// vert-static: a minimal static file server for the VERT SvelteKit build, replacing nginx.
// It does what upstream's nginx/default.conf does: serve files, a directory's index.html, and
// fall back to /index.html for anything else (SPA routes), plus the same security headers.
// Hashed SvelteKit assets (/_app/immutable/) get a year-long immutable Cache-Control.
package main

import (
	"context"
	"errors"
	"fmt"
	"mime"
	"net"
	"net/http"
	"os"
	"os/signal"
	"path"
	"path/filepath"
	"strconv"
	"syscall"
	"time"
)

func main() {
	root := getenv("VERT_ROOT", "/srv/www")
	addr := getenv("VERT_ADDR", ":"+getenv("PORT", "8080"))

	// No /etc/mime.types in the image: the built-in table lacks a few types the build ships.
	for ext, typ := range map[string]string{
		".wasm": "application/wasm", ".mjs": "text/javascript; charset=utf-8", ".js": "text/javascript; charset=utf-8",
		".webmanifest": "application/manifest+json", ".woff": "font/woff", ".woff2": "font/woff2",
		".txt": "text/plain; charset=utf-8", ".ico": "image/x-icon", ".map": "application/json",
	} {
		_ = mime.AddExtensionType(ext, typ)
	}

	l, err := net.Listen("tcp", addr)
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	srv := &http.Server{
		Handler:           handler(root),
		ReadHeaderTimeout: 10 * time.Second,
		IdleTimeout:       120 * time.Second,
	}
	go func() {
		ch := make(chan os.Signal, 1)
		signal.Notify(ch, syscall.SIGTERM, syscall.SIGINT)
		<-ch
		ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
		defer cancel()
		_ = srv.Shutdown(ctx)
	}()
	if err := srv.Serve(l); err != nil && !errors.Is(err, http.ErrServerClosed) {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}

func getenv(k, d string) string {
	if v := os.Getenv(k); v != "" {
		return v
	}
	return d
}

// resolve maps a URL path to a regular file under root: the file itself, a directory's index.html,
// or root/index.html (the SPA fallback, served with 200 as nginx's try_files does).
func resolve(root, urlPath string) (*os.File, os.FileInfo) {
	p := filepath.Join(root, filepath.FromSlash(path.Clean("/"+urlPath)))
	for _, c := range []string{p, filepath.Join(p, "index.html"), filepath.Join(root, "index.html")} {
		f, err := os.Open(c)
		if err != nil {
			continue
		}
		if st, err := f.Stat(); err == nil && st.Mode().IsRegular() {
			return f, st
		}
		f.Close()
	}
	return nil, nil
}

func handler(root string) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		h := w.Header()
		h.Set("X-Frame-Options", "SAMEORIGIN")
		h.Set("X-Content-Type-Options", "nosniff")
		h.Set("Referrer-Policy", "strict-origin-when-cross-origin")
		h.Set("Permissions-Policy", "geolocation=(), microphone=(), camera=()")
		if r.Method != http.MethodGet && r.Method != http.MethodHead {
			h.Set("Allow", "GET, HEAD")
			http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
			return
		}
		f, st := resolve(root, r.URL.Path)
		if f == nil {
			http.Error(w, "not found", http.StatusNotFound)
			return
		}
		defer f.Close()
		if len(r.URL.Path) > 15 && r.URL.Path[:15] == "/_app/immutable" {
			h.Set("Cache-Control", "public, max-age=31536000, immutable")
		} else {
			h.Set("Cache-Control", "no-cache")
		}
		h.Set("ETag", `"`+strconv.FormatInt(st.Size(), 16)+"-"+strconv.FormatInt(st.ModTime().UnixNano(), 16)+`"`)
		http.ServeContent(w, r, st.Name(), st.ModTime(), f)
	})
}
