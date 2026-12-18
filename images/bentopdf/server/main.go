// bentopdf-server: a static file server that reproduces upstream's nginx.conf for BentoPDF (redirects,
// try_files, cache lifetimes, gzip, the generated security headers, the docs CSP and ROBOTS_NOINDEX),
// so the image needs no nginx. Standard library only.
package main

import (
	"compress/gzip"
	"context"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"log"
	"mime"
	"net/http"
	"os"
	"os/signal"
	"path"
	"regexp"
	"strings"
	"sync"
	"syscall"
	"time"
)

const langs = `ar|be|da|de|es|fr|id|it|ko|nl|pl|pt|ru|sk|sv|tr|vi|zh|zh-TW|uk|ja|ca|fa`

type redirect struct {
	re   *regexp.Regexp
	repl string
}

// In nginx.conf order: the first match wins. They match the raw request URI, query included.
var redirects = func() []redirect {
	l := `(/(?:` + langs + `))`
	le := `(/(?:en|` + langs + `))`
	rs := [][2]string{
		{`^/ua(/.*)?$`, `/uk${1}`},
		{`^/en/?(\?.*)?$`, `/${1}`},
		{`^/en/([A-Za-z0-9].*)$`, `/${1}`},
		{`^` + l + `?/src/pages/([a-z0-9][a-z0-9-]*)\.html(\?.*)?$`, `${1}/${2}${3}`},
		{`^` + l + `?/change-text-color(?:\.html)?/?(\?.*)?$`, `${1}/text-color${2}`},
		{`^/tools/?(\?.*)?$`, `/${1}`},
		{`^` + l + `/tools/?(\?.*)?$`, `${1}${2}`},
		{`^/tools/([a-z0-9][a-z0-9-]+?)(?:\.html)?(\?.*)?$`, `/${1}${2}`},
		{`^/(getting-started|contributing)(\?.*)?$`, `/docs/${1}${2}`},
		{`^/self-hosting(/.*)?$`, `/docs/self-hosting${1}`},
		{`^/docs/(.+?)/index\.html(\?.*)?$`, `/docs/${1}/${2}`},
		{`^/docs/index\.html(\?.*)?$`, `/docs/${1}`},
		{`^/docs/(.+?)\.html(\?.*)?$`, `/docs/${1}${2}`},
		{`^/docs/tools/pdf-to-docx/?(\?.*)?$`, `/docs/tools/pdf-to-word${1}`},
		{`^/docs/tools/decrypt-pdf/?(\?.*)?$`, `/docs/tools/unlock-pdf${1}`},
		{`^/docs/tools/encrypt-pdf/?(\?.*)?$`, `/docs/tools/protect-pdf${1}`},
		{`^` + le + `?/index\.html(\?.*)?$`, `${1}/${2}`},
		{`^` + le + `?/pdf-to-docx(?:\.html)?/?(\?.*)?$`, `${1}/pdf-to-word${2}`},
		{`^` + le + `?/decrypt-pdf(?:\.html)?/?(\?.*)?$`, `${1}/unlock-pdf${2}`},
		{`^` + le + `?/encrypt-pdf(?:\.html)?/?(\?.*)?$`, `${1}/protect-pdf${2}`},
		{`^` + le + `?/([a-z0-9][a-z0-9-]*)\.html(\?.*)?$`, `${1}/${2}${3}`},
		{`^(/[^?]*[^/?])/+(\?.*)?$`, `${1}${2}`},
	}
	out := make([]redirect, len(rs))
	for i, r := range rs {
		out[i] = redirect{regexp.MustCompile(r[0]), r[1]}
	}
	return out
}()

var (
	langRe     = regexp.MustCompile(`^/(en|` + langs + `)(/.*)?$`)
	htmlRe     = regexp.MustCompile(`(?i)\.html$`)
	sofficeRe  = regexp.MustCompile(`(?i)/libreoffice-wasm/soffice\.(wasm|data)\.gz$`)
	epochRe    = regexp.MustCompile(`^/((sw\.js|coherentpdf\.browser\.min\.js|qpdf\.wasm)$|(workers|pdfjs-viewer|pdfjs-annotation-viewer)/)`)
	wasmRe     = regexp.MustCompile(`(?i)\.(wasm|wasm\.gz|data|data\.gz)$`)
	assetRe    = regexp.MustCompile(`(?i)\.(js|mjs|css|woff|woff2|ttf|eot|otf|png|jpg|jpeg|gif|ico|svg|webp|avif|mp4|webm|pdf)$`)
	jsonRe     = regexp.MustCompile(`(?i)\.json$`)
	headerRe   = regexp.MustCompile(`add_header\s+(\S+)\s+"(.*)"\s+always;`)
	gzipTypeRe = regexp.MustCompile(`^(text/(html|plain|css|xml|javascript|x-component)|application/(javascript|x-javascript|xml|json|wasm))\b`)
)

const (
	minute = 5 * 60
	hour   = 3600
	year   = 365 * 24 * 3600
	epoch  = -1
)

type header struct{ k, v string }

type server struct {
	root     fs.FS
	headers  []header // security-headers.conf
	docsHdrs []header // security-headers-docs.conf
	noindex  bool
	gzPool   sync.Pool
}

func loadHeaders(file string) []header {
	b, err := os.ReadFile(file)
	if err != nil {
		log.Printf("warning: %v (no security headers from it)", err)
		return nil
	}
	var hs []header
	for _, m := range headerRe.FindAllStringSubmatch(string(b), -1) {
		hs = append(hs, header{m[1], m[2]})
	}
	return hs
}

func (s *server) isFile(p string) bool {
	p = strings.TrimPrefix(path.Clean("/"+p), "/")
	if p == "" || !fs.ValidPath(p) {
		return false
	}
	st, err := fs.Stat(s.root, p)
	return err == nil && st.Mode().IsRegular()
}

// tryFiles is nginx's `try_files $uri $uri.html $uri/index.html`; withExt false is `try_files $uri`.
func (s *server) tryFiles(uri string, withExt bool, extra string) string {
	c := []string{uri}
	if withExt {
		c = append(c, uri+".html", strings.TrimSuffix(uri, "/")+"/index.html")
	}
	if extra != "" {
		c = append(c, extra)
	}
	for _, p := range c {
		if !strings.HasSuffix(p, "/") && s.isFile(p) {
			return p
		}
	}
	return ""
}

type gzWriter struct {
	http.ResponseWriter
	zw      *gzip.Writer
	started bool
	pass    bool
}

func (g *gzWriter) WriteHeader(code int) {
	if !g.started {
		g.started = true
		if code == http.StatusOK {
			h := g.Header()
			h.Del("Content-Length")
			h.Set("Content-Encoding", "gzip")
			g.zw.Reset(g.ResponseWriter)
		} else {
			g.pass = true
		}
	}
	g.ResponseWriter.WriteHeader(code)
}

func (g *gzWriter) Write(b []byte) (int, error) {
	if !g.started {
		g.WriteHeader(http.StatusOK)
	}
	if g.pass {
		return g.ResponseWriter.Write(b)
	}
	return g.zw.Write(b)
}

func (s *server) setCommon(w http.ResponseWriter, docs bool) {
	h := w.Header()
	hs := s.headers
	if docs {
		hs = s.docsHdrs
	}
	for _, x := range hs {
		h.Set(x.k, x.v)
	}
	if s.noindex {
		h.Set("X-Robots-Tag", "noindex, follow")
	}
}

func setExpires(w http.ResponseWriter, secs int) {
	h := w.Header()
	switch {
	case secs == epoch:
		h.Set("Expires", "Thu, 01 Jan 1970 00:00:01 GMT")
		h.Set("Cache-Control", "no-cache")
	case secs > 0:
		h.Set("Expires", time.Now().Add(time.Duration(secs)*time.Second).UTC().Format(http.TimeFormat))
		h.Set("Cache-Control", fmt.Sprintf("max-age=%d", secs))
	}
}

func ctype(name string) string {
	if t := mime.TypeByExtension(path.Ext(name)); t != "" {
		return t
	}
	return "application/octet-stream"
}

// send serves file p (an existing regular file) with the given status for 200-class handling.
func (s *server) send(w http.ResponseWriter, r *http.Request, p string, secs int, gzFile bool) {
	rel := strings.TrimPrefix(p, "/")
	f, err := s.root.Open(rel)
	if err != nil {
		http.Error(w, "internal error", http.StatusInternalServerError)
		return
	}
	defer f.Close()
	st, err := f.Stat()
	if err != nil {
		http.Error(w, "internal error", http.StatusInternalServerError)
		return
	}
	rs, ok := f.(io.ReadSeeker)
	if !ok {
		http.Error(w, "internal error", http.StatusInternalServerError)
		return
	}
	h := w.Header()
	ct := ctype(p)
	if gzFile { // a pre-gzipped file served as its own content type (soffice.*.gz)
		ct = ctype(strings.TrimSuffix(p, ".gz"))
		h.Set("Content-Encoding", "gzip")
		h.Set("Vary", "Accept-Encoding")
	}
	h.Set("Content-Type", ct)
	setExpires(w, secs)
	h.Set("ETag", fmt.Sprintf(`"%x-%x"`, st.ModTime().Unix(), st.Size()))
	out := w
	accepts := strings.Contains(r.Header.Get("Accept-Encoding"), "gzip")
	if !gzFile && accepts && r.Header.Get("Range") == "" && st.Size() >= 1024 && gzipTypeRe.MatchString(ct) {
		h.Set("Vary", "Accept-Encoding")
		h.Set("ETag", "W/"+h.Get("ETag"))
		zw := s.gzPool.Get().(*gzip.Writer)
		g := &gzWriter{ResponseWriter: w, zw: zw}
		defer func() {
			if g.started && !g.pass {
				zw.Close()
			}
			s.gzPool.Put(zw)
		}()
		out = g
	}
	http.ServeContent(out, r, "", st.ModTime(), rs)
}

func (s *server) notFound(w http.ResponseWriter, r *http.Request) {
	h := w.Header()
	if !s.isFile("/404.html") {
		http.Error(w, "404 Not Found", http.StatusNotFound)
		return
	}
	b, _ := fs.ReadFile(s.root, "404.html")
	h.Set("Content-Type", "text/html; charset=utf-8")
	h.Set("Content-Length", fmt.Sprint(len(b)))
	w.WriteHeader(http.StatusNotFound)
	if r.Method != http.MethodHead {
		w.Write(b)
	}
}

func (s *server) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet && r.Method != http.MethodHead {
		w.Header().Set("Allow", "GET, HEAD")
		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
		return
	}
	uri := r.RequestURI
	u := r.URL.Path
	if strings.Contains(u, "\x00") || !strings.HasPrefix(u, "/") {
		http.Error(w, "bad request", http.StatusBadRequest)
		return
	}
	docs := u == "/docs" || strings.HasPrefix(u, "/docs/")
	s.setCommon(w, docs)
	for _, rd := range redirects {
		if rd.re.MatchString(uri) {
			w.Header().Set("Location", rd.re.ReplaceAllString(uri, rd.repl))
			w.Header().Set("Content-Length", "0")
			w.WriteHeader(http.StatusMovedPermanently)
			return
		}
	}
	u = path.Clean(u) + map[bool]string{true: "/", false: ""}[strings.HasSuffix(u, "/") && u != "/"]
	if u == "" {
		u = "/"
	}
	var file string
	secs := 0
	switch {
	case strings.HasPrefix(u, "/pdfjs-viewer/") || strings.HasPrefix(u, "/pdfjs-annotation-viewer/"):
		file, secs = s.tryFiles(u, false, ""), year
	case u == "/docs":
		file, secs = s.tryFiles("/docs/index.html", false, ""), minute
	case strings.HasPrefix(u, "/docs/"):
		file, secs = s.tryFiles(u, true, "/docs/index.html"), minute
	case strings.Contains(u, "/src/pages/"):
		s.notFound(w, r)
		return
	case langRe.MatchString(u):
		file, secs = s.tryFiles(u, true, ""), minute
	case htmlRe.MatchString(u):
		file, secs = s.tryFiles(u, true, ""), hour
	case sofficeRe.MatchString(u):
		if f := s.tryFiles(u, false, ""); f != "" {
			s.send(w, r, f, year, true)
			return
		}
	case epochRe.MatchString(u):
		file, secs = s.tryFiles(u, true, ""), epoch
	case wasmRe.MatchString(u), assetRe.MatchString(u):
		file, secs = s.tryFiles(u, true, ""), year
	case jsonRe.MatchString(u):
		file, secs = s.tryFiles(u, true, ""), epoch
	default:
		file, secs = s.tryFiles(u, true, ""), minute
	}
	if file == "" {
		s.notFound(w, r)
		return
	}
	s.send(w, r, file, secs, false)
}

func main() {
	root := envOr("BENTOPDF_ROOT", "/srv")
	conf := envOr("BENTOPDF_CONF", "/etc/bentopdf")
	s := &server{
		root:     os.DirFS(root),
		headers:  loadHeaders(conf + "/security-headers.conf"),
		docsHdrs: loadHeaders(conf + "/security-headers-docs.conf"),
		noindex:  os.Getenv("ROBOTS_NOINDEX") == "true",
	}
	s.gzPool.New = func() any { zw, _ := gzip.NewWriterLevel(io.Discard, 6); return zw }
	mime.AddExtensionType(".mjs", "application/javascript")
	mime.AddExtensionType(".wasm", "application/wasm")
	mime.AddExtensionType(".webmanifest", "application/manifest+json")
	mime.AddExtensionType(".data", "application/octet-stream")

	srv := &http.Server{
		Addr:              ":" + envOr("PORT", "8080"),
		Handler:           s,
		ReadHeaderTimeout: 10 * time.Second,
		IdleTimeout:       75 * time.Second,
	}
	ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGTERM, syscall.SIGINT)
	defer stop()
	go func() {
		<-ctx.Done()
		c, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		srv.Shutdown(c)
	}()
	if err := srv.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
		log.Fatal(err)
	}
}

func envOr(k, d string) string {
	if v := os.Getenv(k); v != "" {
		return v
	}
	return d
}
