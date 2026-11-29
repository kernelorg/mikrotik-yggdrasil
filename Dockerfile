# syntax=docker/dockerfile:1
#
# Yggdrasil for RouterOS containers (arm64, arm/v7, amd64).
#
# The build stage always runs on the build host's architecture
# (--platform=$BUILDPLATFORM) and cross-compiles with Go, so no QEMU is needed.
# The runtime image is busybox:musl (~1 MB) plus two static binaries. There
# are no RUN steps in the runtime stage either.

ARG GO_VERSION=1.26
ARG BUSYBOX_VERSION=1.37.0

FROM --platform=$BUILDPLATFORM docker.io/library/golang:${GO_VERSION}-alpine AS build
ARG YGGDRASIL_VERSION
ARG TARGETOS
ARG TARGETARCH
ARG TARGETVARIANT
RUN apk add --no-cache git
WORKDIR /src
RUN test -n "$YGGDRASIL_VERSION" || { echo "YGGDRASIL_VERSION build-arg is required" >&2; exit 1; } \
 && git -c advice.detachedHead=false clone --depth 1 --branch "v${YGGDRASIL_VERSION}" \
        https://github.com/yggdrasil-network/yggdrasil-go.git .
RUN go mod download
# Same ldflags as upstream ./build (version info, -s -w). No UPX: a compressed
# binary is unpacked into anonymous memory on every start, so it saves flash
# but costs RAM, which matters more on a router.
RUN set -eu; \
    export CGO_ENABLED=0 GOOS="$TARGETOS" GOARCH="$TARGETARCH"; \
    if [ "$TARGETARCH" = arm ]; then export GOARM="${TARGETVARIANT#v}"; GOARM="${GOARM:-7}"; fi; \
    pkg=github.com/yggdrasil-network/yggdrasil-go/src/version; \
    ldflags="-s -w -buildid= -X $pkg.buildName=yggdrasil -X $pkg.buildVersion=${YGGDRASIL_VERSION}"; \
    mkdir -p /out; \
    for cmd in yggdrasil yggdrasilctl; do \
        go build -trimpath -ldflags="$ldflags" -o "/out/$cmd" "./cmd/$cmd"; \
    done; \
    ls -l /out

# Bare binaries, used for the release archives: docker buildx build --target binaries
FROM scratch AS binaries
COPY --from=build /out/ /

FROM docker.io/library/busybox:${BUSYBOX_VERSION}-musl
ARG YGGDRASIL_VERSION
LABEL org.opencontainers.image.title="mikrotik-yggdrasil" \
      org.opencontainers.image.description="Yggdrasil mesh network node, small image for MikroTik RouterOS containers" \
      org.opencontainers.image.source="https://github.com/kernelorg/mikrotik-yggdrasil" \
      org.opencontainers.image.licenses="LGPL-3.0-only" \
      org.opencontainers.image.version="${YGGDRASIL_VERSION}"
COPY --from=build /out/yggdrasil /out/yggdrasilctl /usr/bin/
COPY --chmod=0755 entrypoint.sh /usr/bin/entrypoint.sh
VOLUME ["/var/lib/yggdrasil"]
ENTRYPOINT ["/usr/bin/entrypoint.sh"]
