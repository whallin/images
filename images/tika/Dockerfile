# syntax=docker/dockerfile:1
# Tika server (standard: no tesseract/gdal; paperless does the OCR) on a jlink'd JRE, with AppCDS archives for the
# server and its forked parser JVM generated at build time. Distroless cc: libstdc++ for libjvm, no shell.

FROM eclipse-temurin:25-jdk-noble@sha256:0538ad255ad3893e3598b0b46f0314ae258481d483428c28f0ec3743602ac210 AS build
ARG VERSION SOURCE_DATE_EPOCH=0
ENV DEBIAN_FRONTEND=noninteractive
RUN --mount=type=cache,target=/var/cache/apt,sharing=locked --mount=type=cache,target=/var/lib/apt,sharing=locked \
    rm -f /etc/apt/apt.conf.d/docker-clean && apt-get update -q \
 && apt-get install -qy --no-install-recommends curl gnupg unzip

# The Apache distribution zip, verified against the project's signing keys.
WORKDIR /dl
RUN a=tika-server-standard-${VERSION:?}.zip u=https://archive.apache.org/dist/tika \
 && curl -fsSLO https://downloads.apache.org/tika/KEYS -O "$u/$VERSION/$a" -O "$u/$VERSION/$a.asc" \
 && gpg -q --import KEYS && gpg --verify "$a.asc" "$a" \
 && unzip -q "$a" -d /opt/tika && rm -rf /dl /opt/tika/bin \
 && mv /opt/tika/tika-server-standard-*.jar /opt/tika/tika-server.jar

# Only the modules the jars use (jdeps), plus: charsets (legacy encodings in mail/text), crypto.ec (signed
# documents), unsupported (sun.misc.Unsafe users), management (the server's JMX metrics).
RUN mods="$(jdeps --multi-release 25 --ignore-missing-deps --print-module-deps -cp '/opt/tika/lib/*' /opt/tika/tika-server.jar)" \
 && jlink --add-modules "$mods,jdk.charsets,jdk.crypto.ec,jdk.unsupported,jdk.management" --strip-debug \
      --no-header-files --no-man-pages --compress=zip-6 --generate-cds-archive --output /opt/jre

COPY tika-config.json /opt/tika/
COPY train/ /train/
COPY train.sh /train.sh
ENV PATH=/opt/jre/bin:$PATH
# Timestamps first: CDS validates the jars' mtimes.
RUN find /opt -exec touch -h -d "@$SOURCE_DATE_EPOCH" {} + \
 && /train.sh

FROM gcr.io/distroless/cc-debian13@sha256:d3060f1f46d2e4b2e11b5dfc1244df4402ec9f3e3cc2ecca5eae6bd1ee76890a
COPY --from=build /opt/jre /opt/jre
COPY --from=build /opt/tika /opt/tika
# java is on PATH for the forked parser JVM, which the server starts itself.
ENV PATH=/opt/jre/bin
# Serial GC and small stacks: the server idles on a few MiB and the parser JVM is started once and reused.
# Heap capped by the container limit (both JVMs; JAVA_TOOL_OPTIONS from the user replaces this).
ENV JAVA_TOOL_OPTIONS=-XX:MaxRAMPercentage=50
USER 65532:65532
EXPOSE 9998
ENTRYPOINT ["java", "-XX:SharedArchiveFile=/opt/tika/server.jsa", "-XX:+UseSerialGC", "-Xss512k", "-Xms16m", "-XX:MinHeapFreeRatio=10", "-XX:MaxHeapFreeRatio=30", "-XX:TieredStopAtLevel=1", "-jar", "/opt/tika/tika-server.jar", "-c", "/opt/tika/tika-config.json", "-h", "0.0.0.0"]
