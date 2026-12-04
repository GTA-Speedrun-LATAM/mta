# Engine build. Source is a pinned commit of MTA 1.7 (nightly)
# (docker/engine/ref + docker/engine/build, overridable with the
# MTA_BUILD_REF / MTA_BUILD_NUMBER repository variables). The image compiles
# the core and applies the server-only patches; the network module comes from
# MTA's CDN and is checked against engine/net-sha256.
# Base images are pinned by digest. docker.yml overrides them from the
# BUILD_BASE_IMAGE / RUNTIME_BASE_IMAGE repository variables.
ARG BUILD_BASE_IMAGE=ghcr.io/multitheftauto/mtasa-blue-build:latest@sha256:4a077ba7fcbe8c40902dce37c2483c330c100c380b60b1195a28bf147912abdf
# Must be declared before the first FROM to be usable in a FROM instruction.
ARG RUNTIME_BASE_IMAGE=debian:trixie-slim@sha256:a72b4433de1cf7d6bae0c4cee74d0547f58601a643b3375f070c51600d63b6b2
FROM ${BUILD_BASE_IMAGE} AS engine

# The build image declares VOLUME /build, so builds written there are dropped
# between RUN layers. Build in /src instead.
WORKDIR /src

ARG MTA_BUILD_REF=
ARG MTA_BUILD_NUMBER=
ARG MTA_NET_SHA256=

COPY engine/repo engine/ref engine/build engine/net-sha256 /tmp/engine-ref/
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
    for patch in /tmp/engine-patches/*.patch; do git apply "$patch"; done

# Version type and build number must match the network module (the nightly
# net.so is "untested", 1.7.0-7.<build>) or the server refuses to load it. The
# 60 day expiry of untested builds is only compiled on Windows.
RUN set -eux; \
    cd /src; \
    printf '%s\n' \
        '#pragma once' \
        '' \
        '#undef MTASA_VERSION_TYPE' \
        '#define MTASA_VERSION_TYPE VERSION_TYPE_UNTESTED' \
        '#undef MTASA_VERSION_BUILD' \
        "#define MTASA_VERSION_BUILD $(cat /tmp/resolved-build)" \
        > Shared/build_overrides.h

RUN cd /src && /docker-entrypoint.sh --arch=x64

# Only the x64 network module is needed (install_data would fetch every
# platform). The CDN file is not versioned: refuse to ship one that changed.
RUN set -eux; \
    cd /src; \
    sha="${MTA_NET_SHA256:-$(cat /tmp/engine-ref/net-sha256)}"; \
    curl -fsSL https://mirror-cdn.multitheftauto.com/bdata/net_64.so -o Bin/server/x64/net.so; \
    echo "$sha  Bin/server/x64/net.so" | sha256sum -c -

# Release build carries debug symbols (deathmatch.so ~293MB). Strip before
# packing it into the image and the volume.
RUN cd /src && strip --strip-unneeded Bin/server/mta-server64 Bin/server/x64/*.so

RUN printf '%s-%s\n' "$(cat /tmp/resolved-ref)" "$(cat /tmp/resolved-build)" > /tmp/engine-version


FROM ${RUNTIME_BASE_IMAGE}

LABEL org.opencontainers.image.title="Speedrun LATAM" \
      org.opencontainers.image.description="Runtime image for Speedrun LATAM (Motor: MTA:SA 1.7)"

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