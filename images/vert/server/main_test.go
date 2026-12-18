package main

import (
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"testing"
)

func TestHandler(t *testing.T) {
	root := t.TempDir()
	os.MkdirAll(filepath.Join(root, "about"), 0o755)
	os.WriteFile(filepath.Join(root, "index.html"), []byte("root"), 0o644)
	os.WriteFile(filepath.Join(root, "about", "index.html"), []byte("about"), 0o644)
	os.WriteFile(filepath.Join(root, "a.wasm"), []byte("\x00asm"), 0o644)
	h := handler(root)
	for path, want := range map[string]string{"/": "root", "/about": "about", "/about/": "about", "/nope/x": "root", "/../../etc/passwd": "root", "/a.wasm": "\x00asm"} {
		rec := httptest.NewRecorder()
		h.ServeHTTP(rec, httptest.NewRequest("GET", path, nil))
		if rec.Code != 200 || rec.Body.String() != want {
			t.Errorf("%s: %d %q, want 200 %q", path, rec.Code, rec.Body.String(), want)
		}
	}
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequest("POST", "/", nil))
	if rec.Code != http.StatusMethodNotAllowed {
		t.Errorf("POST: %d", rec.Code)
	}
}
