# syntax=docker/dockerfile:1
# paperless-ngx repacked. Upstream is Debian trixie + s6-overlay + apt packages (OCR toolchain, gnupg,
# MariaDB/PostgreSQL clients) + a Python 3.14 environment that includes the optional AI stack (torch,
# sentence-transformers, llama-index, openai, ollama), zxing-cpp and flower, running as root and dropping to uid 1000.
# Here: the application, the frontend and the Python environment are upstream's (pruned of the packages above), the
# OCR binaries (Ghostscript, Tesseract eng + swe, qpdf, unpaper, pngquant, jbig2enc, poppler pdftoppm/pdfinfo) are
# copied with their shared-library closure onto distroless cc, and a static Go supervisor (supervisor/main.go) does
# what the s6 tree does. Runs as 99:100 (Unraid's nobody:users). No shell, curl, apt or HEALTHCHECK.
# Port 8000. Needs PostgreSQL (or SQLite) and Redis (Valkey works); see README.md for what is not available.
ARG GO=golang:1.27.5-alpine3.25@sha256:8a75a689dd0c842764e6df05ff6d8a06fd2c2824f3668352f747bef28e6b39fa
ARG BASE=gcr.io/distroless/cc-debian13@sha256:d3060f1f46d2e4b2e11b5dfc1244df4402ec9f3e3cc2ecca5eae6bd1ee76890a

FROM ghcr.io/paperless-ngx/paperless-ngx:3.6.3@sha256:51992fd0d2b070a52c55b389025ee13d80991f05828f3c07b360e15d6a58b517 AS upstream

# ---- rootfs: prune the Python environment, then collect everything the final image needs under /out ----
FROM upstream AS rootfs
# Swedish OCR data (tessdata_fast 4.1.0, the same models Debian's tesseract-ocr-* packages ship).
ADD --checksum=sha256:f7304988d41f833efebcc2d529df54b1903ecebbc3da1faabd19a0fddd4fe586 https://github.com/tesseract-ocr/tessdata_fast/raw/4.1.0/swe.traineddata /swe.traineddata
ARG UI_LOCALES="en-US en-GB sv-SE"
RUN <<'ROOTFS'
#!/bin/sh
set -eu
site=/usr/local/lib/python3.14/site-packages
du -sk /usr/local /usr/src/paperless | sed 's/^/before (KiB): /'

# Not used: the torch stack (sentence-transformers, transformers, tokenizers, safetensors, huggingface-hub; only the
# "huggingface" embedding backend loads it), the OpenAI SDK and llama-index's OpenAI integrations (only the
# "openai-like" backend), barcodes (zxing-cpp is imported only when a barcode feature is on), HEIC support
# (pillow-heif with its bundled libheif, libde265 and x265; OCRmyPDF imports it inside try/except), flower, the
# MariaDB client and the transitive dependencies only they pull in. llama-index-core, the Ollama LLM and embedding
# integrations, ollama and sqlite-vec stay: AI suggestions, chat and the LLM index work against an Ollama server.
# `uv pip check` below fails the build if a kept package misses one, and the import check covers the lazy imports.
uv pip uninstall --system \
  flower hf-xet huggingface-hub llama-index-embeddings-huggingface llama-index-embeddings-openai \
  llama-index-embeddings-openai-like llama-index-llms-openai llama-index-llms-openai-like mpmath mysqlclient \
  openai pillow-heif prometheus-client safetensors sentence-transformers shellingham sympy tokenizers torch tornado \
  transformers typer zxing-cpp 2>&1
uv pip check --system
(cd /usr/src/paperless/src && DJANGO_SETTINGS_MODULE=paperless.settings PAPERLESS_SECRET_KEY=build-time-only-0123456789abcdef0123456789 python3 -B -c \
  'import django; django.setup(); import llama_index.core, llama_index.llms.ollama, llama_index.embeddings.ollama, ollama, sqlite_vec, paperless_ai.client, paperless_ai.embedding, paperless_ai.indexing, paperless_ai.chat, paperless_ai.vector_store')

# Build/test leftovers inside the kept packages and the interpreter.
find "$site" -type d \( -name tests -o -name __pycache__ \) -prune -exec rm -rf {} +
find "$site" -type f \( -name '*.pyi' -o -name '*.c' -o -name '*.h' -o -name '*.pxd' -o -name '*.pyx' \) -delete
rm -rf "$site"/pip "$site"/pip-* /usr/local/lib/python3.14/test /usr/local/lib/python3.14/idlelib \
  /usr/local/lib/python3.14/tkinter /usr/local/lib/python3.14/turtledemo /usr/local/lib/python3.14/ensurepip \
  /usr/local/lib/python3.14/config-3.14-x86_64-linux-gnu /usr/local/lib/python3.14/lib-dynload/_tkinter*
# The Angular build is one full copy of the frontend per UI language (8 MiB each, 38 of them, twice: the sources and
# the collected static folder's symlinks to them). Keep the languages in UI_LOCALES; the others are not selectable.
# upstream's deduplicate.py turned identical files of the collected static folder into symlinks (often to another
# language's copy): make them real files first, or pruning a language breaks the links of the ones kept.
cp -RL /usr/src/paperless/static /usr/src/paperless/static.real
rm -rf /usr/src/paperless/static
mv /usr/src/paperless/static.real /usr/src/paperless/static
for d in /usr/src/paperless/src/documents/static/frontend /usr/src/paperless/static/frontend; do
  for l in "$d"/*/; do
    l="${l%/}"
    case " $UI_LOCALES " in *" ${l##*/} "*) ;; *) rm -rf "$l" ;; esac
  done
done
find /usr/src/paperless -name '*.map' -delete
# Bytecode for the read-only filesystem (upstream compiles at container start). Checked by hash only.
# Test suites and their fixtures in the application (upstream's `src/` keeps them next to the code).
find /usr/src/paperless/src -type d -name tests -prune -exec rm -rf {} +
rm -rf /usr/src/paperless/src/paperless_testing /usr/src/paperless/src/conftest.py
python3 -m compileall -q -j 0 --invalidation-mode unchecked-hash /usr/local/lib/python3.14 /usr/src/paperless/src

# The application must still import with the packages gone (settings, celery, ASGI app, the consumer's
# mail, OCR and classifier dependencies).
cd /usr/src/paperless/src
PAPERLESS_SECRET_KEY=build PYTHONDONTWRITEBYTECODE=1 python3 -c '
import django, os
os.environ["DJANGO_SETTINGS_MODULE"] = "paperless.settings"
django.setup()
import paperless.asgi, paperless.celery, documents.tasks, documents.classifier, paperless_mail.mail, ocrmypdf, sklearn.neural_network, magic, psycopg, granian, uvloop
print("imports ok")'

mkdir -p /out/usr/local/bin /out/usr/share/misc /out/etc /out/usr/src
cp -a /usr/local/lib /out/usr/local/lib
rm -rf /out/usr/local/lib/pkgconfig
cp -a /usr/local/bin/python3.14 /out/usr/local/bin/python3.14
ln -s python3.14 /out/usr/local/bin/python3
cp -a /usr/src/paperless /out/usr/src/paperless
rm -rf /out/usr/src/paperless/data /out/usr/src/paperless/media /out/usr/src/paperless/consume /out/usr/src/paperless/export \
  /out/usr/src/paperless/.gnupg
chown 99:100 /out/usr/src/paperless

# OCR binaries (qpdf's CLI is not used by OCRmyPDF, which uses pikepdf's bundled libqpdf; it is kept as upstream ships it).
bins=""
for b in gs tesseract qpdf unpaper pngquant pdftoppm pdfinfo jbig2; do
  p="$(command -v "$b")" || { echo "missing binary $b" >&2; exit 1; }
  bins="$bins $p"
  cp -L --parents "$p" /out
done
# Data the binaries read at runtime.
for d in /usr/share/ghostscript /etc/ghostscript /var/lib/ghostscript /usr/share/color /usr/share/fonts /etc/fonts \
  /usr/share/fontconfig /usr/share/tesseract-ocr /usr/lib/file /usr/share/zoneinfo; do
  if [ -e "$d" ]; then cp -a --parents "$d" /out; fi
done
cp -a /usr/share/misc/magic.mgc /out/usr/share/misc/magic.mgc
cp -a /etc/mime.types /out/etc/mime.types
rm -rf /out/usr/share/zoneinfo/posix /out/usr/share/zoneinfo/right
# Tesseract: English (default), Swedish, and the orientation/script data OCRmyPDF's rotation uses.
tess="$(find /out/usr/share/tesseract-ocr -type d -name tessdata)"
rm -f "$tess"/deu.traineddata "$tess"/fra.traineddata "$tess"/ita.traineddata "$tess"/spa.traineddata
cp /swe.traineddata "$tess/swe.traineddata"
ls "$tess"
# LiberationSerif is the thumbnail font for text files; paperless looks it up at a fixed path.
font="$(find /usr/share/fonts -name LiberationSerif-Regular.ttf | head -n 1)"
mkdir -p /out/usr/share/fonts/liberation
cp "$font" /out/usr/share/fonts/liberation/LiberationSerif-Regular.ttf

# Shared-library closure of every ELF that is run or loaded (libmagic is dlopen'ed by python-magic, so it is
# named). The C library itself comes from the distroless base.
export LD_LIBRARY_PATH=/usr/local/lib
{ find /usr/local -type f \( -name '*.so' -o -name '*.so.*' \); echo "$bins" | tr ' ' '\n'; \
  echo /usr/local/bin/python3.14; echo /usr/lib/x86_64-linux-gnu/libmagic.so.1; } | sort -u | xargs ldd > /ldd.txt 2>/dev/null || true
# Wheels bundle their own libraries (numpy.libs/libquadmath-<hash>.so, ...) that sibling libraries find only
# through the RPATH of the module that loads them: those must exist under site-packages, anything else is missing.
grep 'not found' /ldd.txt | awk '{print $1}' | sort -u > /nf.txt || true
while read -r lib; do
  if [ -z "$(find "$site" -name "$lib" -print -quit)" ]; then echo "unresolved shared library: $lib" >&2; exit 1; fi
done < /nf.txt
grep -o '=> /[^ ]*' /ldd.txt | cut -c4- | sed 's,^/lib/,/usr/lib/,' | sort -u \
  | grep -vE '^/usr/local/|/(ld-linux-x86-64|libc|libm|libdl|libpthread|librt|libutil|libresolv|libanl|libnss_[a-z]+)\.so' > /libs.txt
echo /usr/lib/x86_64-linux-gnu/libmagic.so.1 >> /libs.txt
tar -chf - -T /libs.txt 2> /dev/null | tar -xf - -C /out
echo "$(wc -l < /libs.txt) shared libraries"
find /out -xtype l | sed 's/^/broken symlink: /'

# Users, and the folders paperless writes to (owned by 99:100 in the final image).
printf 'root:x:0:0:root:/root:/sbin/nologin\npaperless:x:99:100:paperless:/usr/src/paperless:/sbin/nologin\n' > /out/etc/passwd
printf 'root:x:0:\nusers:x:100:\n' > /out/etc/group
mkdir -p /vol/data /vol/media /vol/consume /vol/export
du -sk /out | sed 's/^/rootfs (KiB): /'
du -k -d3 /out | sort -rn | head -25
du -k -d2 /out/usr/src/paperless /out/usr/local/lib/python3.14/site-packages | sort -rn | head -40
du -k -d3 /out/usr/src/paperless/src/documents /out/usr/src/paperless/static | sort -rn | head -25
echo "symlinks in static: $(find /out/usr/src/paperless/static -type l | wc -l); hardlinked files: $(find /out/usr/src/paperless -type f -links +1 | wc -l); maps: $(find /out/usr/src/paperless -name '*.map' | wc -l)"
ROOTFS

# ---- supervisor: static Go binary ----
FROM --platform=$BUILDPLATFORM ${GO} AS supervisor
ARG TARGETARCH
ENV CGO_ENABLED=0 GOOS=linux GOARCH=$TARGETARCH GOAMD64=v3 GOTOOLCHAIN=local GOFLAGS=-mod=readonly
WORKDIR /src
COPY supervisor/ ./
RUN --mount=type=cache,target=/root/.cache/go-build \
    go vet ./... \
 && go build -trimpath -buildvcs=false -ldflags '-w -buildid=' -o /out/paperless-supervisor .

# ---- check: the python environment must load on the distroless base (exec form, no shell) ----
FROM ${BASE} AS check
COPY --from=rootfs /out/ /
ENV LD_LIBRARY_PATH=/usr/local/lib PYTHONDONTWRITEBYTECODE=1
RUN ["/usr/local/bin/python3", "-c", "import uvloop, magic, psycopg, ocrmypdf, pikepdf, sklearn.neural_network, lxml.etree, hiredis, PIL, tantivy, granian; open('/checked', 'w').close()"]

# ---- final ----
FROM ${BASE}
COPY --from=check /checked /checked
COPY --from=rootfs /out/ /
COPY --from=rootfs --chown=99:100 /vol/ /usr/src/paperless/
COPY --from=supervisor /out/paperless-supervisor /usr/local/bin/paperless-supervisor
WORKDIR /usr/src/paperless/src
ENV PATH=/usr/local/bin:/usr/bin:/bin \
    LD_LIBRARY_PATH=/usr/local/lib \
    HOME=/usr/src/paperless \
    PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PYTHONWARNINGS="ignore:::django.http.response:517" \
    PNGX_CONTAINERIZED=1 \
    PAPERLESS_SRC_DIR=/usr/src/paperless/src
VOLUME ["/usr/src/paperless/data", "/usr/src/paperless/media", "/usr/src/paperless/consume", "/usr/src/paperless/export"]
EXPOSE 8000
USER 99:100
ENTRYPOINT ["/usr/local/bin/paperless-supervisor"]
