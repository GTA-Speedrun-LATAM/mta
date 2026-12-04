# Engine build, for MTA 1.6 or 1.7 (build arg MTA_VERSION). Each version pins
# its source commit, build number, version type and network module under
# docker/engine/<version>/; the MTA_BUILD_REF / MTA_BUILD_NUMBER /
# MTA_NET_SHA256 build args override the files. The image compiles the core and
# applies the server-only patches (engine/patches plus the version's own).
# Base images are pinned by digest.
ARG MTA_VERSION=1.6
ARG BUILD_BASE_IMAGE_16=ghcr.io/multitheftauto/mtasa-blue-build:1.6.0@sha256:6cb7472b52a0cbe36527501ae7112f05b94fdd6c50496666dd7f222cbf54dadc
ARG BUILD_BASE_IMAGE_17=ghcr.io/multitheftauto/mtasa-blue-build:latest@sha256:4a077ba7fcbe8c40902dce37c2483c330c100c380b60b1195a28bf147912abdf
# Must be declared before the first FROM to be usable in a FROM instruction.
ARG RUNTIME_BASE_IMAGE=debian:trixie-slim@sha256:a72b4433de1cf7d6bae0c4cee74d0547f58601a643b3375f070c51600d63b6b2

FROM ${BUILD_BASE_IMAGE_16} AS build-1.6
FROM ${BUILD_BASE_IMAGE_17} AS build-1.7
FROM build-${MTA_VERSION} AS engine
ARG MTA_VERSION

# The build image declares VOLUME /build, so builds written there are dropped
# between RUN layers. Build in /src instead.
WORKDIR /src

ARG MTA_BUILD_REF=
ARG MTA_BUILD_NUMBER=
ARG MTA_NET_SHA256=

COPY engine/repo /tmp/engine-ref/
COPY engine/${MTA_VERSION}/ /tmp/engine-ref/
COPY engine/patches /tmp/engine-patches/

RUN apt-get update \
    && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        git ca-certificates curl \
    && rm -rf /var/lib/apt/lists/*

RUN set -eux; \
    repo="$(cat /tmp/engine-ref/repo)"; \
    ref="${MTA_BUILD_REF:-$(cat /tmp/engine-ref/ref)}"; \
    build="${MTA_BUILD_NUMBER:-$(cat /tmp/engine-ref/build)}"; \
    printf '%s\n' "$ref" > /tmp/resolved-ref; \
    printf '%s\n' "$build" > /tmp/resolved-build; \
    git init /src; \
    cd /src; \
    git remote add origin "$repo"; \
    git fetch --depth 1 origin "$ref"; \
    git checkout -q FETCH_HEAD; \
    for patch in /tmp/engine-patches/*.patch /tmp/engine-ref/patches/*.patch; do \
        [ -e "$patch" ] || continue; \
        git apply "$patch"; \
    done

# Version type and build number must match the network module or the server
# refuses to load it (the 1.7 nightly net.so is "untested"; the 60 day expiry of
# untested builds is only compiled on Windows).
RUN set -eux; \
    cd /src; \
    printf '%s\n' \
        '#pragma once' \
        '' \
        '#undef MTASA_VERSION_TYPE' \
        "#define MTASA_VERSION_TYPE $(cat /tmp/engine-ref/version-type)" \
        '#undef MTASA_VERSION_BUILD' \
        "#define MTASA_VERSION_BUILD $(cat /tmp/resolved-build)" \
        > Shared/build_overrides.h

RUN cd /src && if [ -x /docker-entrypoint.sh ]; then \
        /docker-entrypoint.sh --arch=x64; \
    else \
        ./linux-build.sh --arch=x64; \
    fi

# Only the x64 network module is needed (install_data would fetch every
# platform). The CDN file is not versioned: refuse to ship one that changed.
RUN set -eux; \
    cd /src; \
    sha="${MTA_NET_SHA256:-$(cat /tmp/engine-ref/net-sha256)}"; \
    curl -fsSL "$(cat /tmp/engine-ref/net-url)" -o Bin/server/x64/net.so; \
    echo "$sha  Bin/server/x64/net.so" | sha256sum -c -

# Release build carries debug symbols (deathmatch.so ~293MB). Strip before
# packing it into the image and the volume.
RUN cd /src && strip --strip-unneeded Bin/server/mta-server64 Bin/server/x64/*.so

# The volume refreshes its engine when this marker changes, so it includes a
# hash of the binary: patches or version type can change on the same ref/build.
RUN cd /src && printf '%s-%s-%s\n' "$(cat /tmp/resolved-ref)" "$(cat /tmp/resolved-build)" \
    "$(sha256sum Bin/server/x64/deathmatch.so | cut -c1-8)" > /tmp/engine-version


FROM ${RUNTIME_BASE_IMAGE}

ARG MTA_VERSION
LABEL org.opencontainers.image.title="Speedrun LATAM" \
      org.opencontainers.image.description="Runtime image for Speedrun LATAM (Motor: MTA:SA)" \
      org.opencontainers.image.version.mta="${MTA_VERSION}"

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
    bash \
    ca-certificates \
    curl \
    fontconfig \
    git \
    iproute2 \
    libncursesw6 \
    libstdc++6 \
    lsof \
    nginx-light \
    openssl \
    python3 \
    python3-pip \
    python3-venv \
    rsync \
    sqlite3 \
    tar \
    tzdata \
    zlib1g \
    && rm -rf /var/lib/apt/lists/* \
    && useradd -d /home/container -m container

RUN python3 -m pip install --no-cache-dir --break-system-packages 'boto3>=1.34,<2'

# Built engine, copied into the volume by install-server.sh and entrypoint.sh.
COPY --from=engine /src/Bin/server/mta-server64 /opt/mta-runtime/mta-server64
COPY --from=engine /src/Bin/server/x64 /opt/mta-runtime/x64
COPY --from=engine /tmp/engine-version /opt/mta-runtime/version

COPY ghosts_server /opt/ghosts_server
RUN python3 -m venv /opt/ghosts-venv \
    && /opt/ghosts-venv/bin/pip install --no-cache-dir -r /opt/ghosts_server/requirements.txt

COPY entrypoint.sh /entrypoint.sh
COPY install-server.sh /opt/install-server.sh
COPY sync-excludes.txt /opt/sync-excludes.txt
COPY deploy_agent /opt/deploy_agent
COPY nginx/nginx.conf.template /opt/nginx/nginx.conf.template
RUN chmod +x /entrypoint.sh /opt/install-server.sh /opt/mta-runtime/mta-server64

# Wings runs the server process with the configured pterodactyl user (999:988).
# The installation container runs as root, which is required to read Wings'
# 0700 installation directory mounted at /mnt/install. Do not set USER here.
# MTA reads its console via getwchar(). With the C/POSIX locale any non-ASCII
# byte leaves stdin permanently broken until the process restarts, so keep the
# server process in a UTF-8 locale.
ENV USER=container HOME=/home/container LANG=C.UTF-8
WORKDIR /home/container

STOPSIGNAL SIGTERM
CMD ["/bin/bash", "/entrypoint.sh"]