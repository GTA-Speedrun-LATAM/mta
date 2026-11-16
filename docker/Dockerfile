# Engine build. The source ref lives in docker/engine/commit and the
# server-only patches in docker/engine/patches. The official MTA build image
# already contains every compiler and library the server needs.
# Base images are pinned by digest. docker.yml overrides them from the
# BUILD_BASE_IMAGE / RUNTIME_BASE_IMAGE repository variables.
ARG BUILD_BASE_IMAGE=ghcr.io/multitheftauto/mtasa-blue-build:latest@sha256:4a077ba7fcbe8c40902dce37c2483c330c100c380b60b1195a28bf147912abdf
FROM ${BUILD_BASE_IMAGE} AS engine

# The build image declares VOLUME /build, so builds written there are dropped
# between RUN layers. Build in /src instead.
WORKDIR /src

# MTA build number. docker.yml derives it from the release tag.
ARG ENGINE_BUILD_NUMBER=1

COPY engine/commit engine/repo /tmp/engine-ref/
COPY engine/patches /tmp/engine-patches/

RUN apt-get update \
    && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends git ca-certificates \
    && rm -rf /var/lib/apt/lists/*

RUN set -eux; \
    repo="$(cat /tmp/engine-ref/repo)"; \
    ref="$(cat /tmp/engine-ref/commit)"; \
    git init /src; \
    cd /src; \
    git remote add origin "$repo"; \
    git fetch --depth 1 origin "$ref"; \
    git checkout -q FETCH_HEAD; \
    for patch in /tmp/engine-patches/*.patch; do git apply "$patch"; done

# Same overrides the fork's CI uses for a public server build: Neon identity
# plus MTASA_SKIP_VERSION_CHECKS because net.so is published by MTA's CDN with
# an official build tag.
RUN set -eux; \
    cd /src; \
    printf '%s\n' \
        '#pragma once' \
        '' \
        '#undef MTASA_VERSION_TYPE' \
        '#define MTASA_VERSION_TYPE VERSION_TYPE_UNSTABLE' \
        '#undef MTASA_VERSION_BUILD' \
        "#define MTASA_VERSION_BUILD ${ENGINE_BUILD_NUMBER}" \
        '#define MTASA_SKIP_VERSION_CHECKS' \
        > Shared/build_overrides.h

RUN cd /src && /docker-entrypoint.sh --arch=x64 && utils/premake5 install_data

# Release build carries debug symbols (deathmatch.so ~293MB). Strip before
# packing it into the image and the volume.
RUN cd /src && strip --strip-unneeded Bin/server/mta-server64 Bin/server/x64/*.so


ARG RUNTIME_BASE_IMAGE=debian:trixie-slim@sha256:a72b4433de1cf7d6bae0c4cee74d0547f58601a643b3375f070c51600d63b6b2
FROM ${RUNTIME_BASE_IMAGE}

LABEL org.opencontainers.image.title="Speedrun LATAM" \
      org.opencontainers.image.description="Runtime image for Speedrun LATAM (San Andreas Online engine)"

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
COPY engine/commit /opt/mta-runtime/version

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