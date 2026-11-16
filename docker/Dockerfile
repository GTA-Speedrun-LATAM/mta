# Engine build. Source is the SA:O release tag that the client uses
# (docker/engine/ref + docker/engine/build, overridable with the
# SAO_BUILD_REF / SAO_BUILD_NUMBER repository variables). The image compiles
# the core and applies the server-only patches; the network module is taken
# from that same release asset, never from MTA's CDN.
# Base images are pinned by digest. docker.yml overrides them from the
# BUILD_BASE_IMAGE / RUNTIME_BASE_IMAGE repository variables.
ARG BUILD_BASE_IMAGE=ghcr.io/multitheftauto/mtasa-blue-build:latest@sha256:4a077ba7fcbe8c40902dce37c2483c330c100c380b60b1195a28bf147912abdf
# Must be declared before the first FROM to be usable in a FROM instruction.
ARG RUNTIME_BASE_IMAGE=debian:trixie-slim@sha256:a72b4433de1cf7d6bae0c4cee74d0547f58601a643b3375f070c51600d63b6b2
FROM ${BUILD_BASE_IMAGE} AS engine

# The build image declares VOLUME /build, so builds written there are dropped
# between RUN layers. Build in /src instead.
WORKDIR /src

ARG SAO_BUILD_REF=
ARG SAO_BUILD_NUMBER=

COPY engine/repo engine/ref engine/build /tmp/engine-ref/
COPY engine/patches /tmp/engine-patches/

RUN apt-get update \
    && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        git ca-certificates curl \
    && rm -rf /var/lib/apt/lists/*

RUN set -eux; \
    repo="$(cat /tmp/engine-ref/repo)"; \
    ref="${SAO_BUILD_REF:-$(cat /tmp/engine-ref/ref)}"; \
    build="${SAO_BUILD_NUMBER:-$(cat /tmp/engine-ref/build)}"; \
    printf '%s\n' "$ref" > /tmp/resolved-ref; \
    printf '%s\n' "$build" > /tmp/resolved-build; \
    git init /src; \
    cd /src; \
    git remote add origin "$repo"; \
    git fetch --depth 1 origin "$ref"; \
    git checkout -q FETCH_HEAD; \
    for patch in /tmp/engine-patches/*.patch; do git apply "$patch"; done

# Same overrides the SA:O release pipeline uses. MTASA_SKIP_VERSION_CHECKS is
# required because the network module carries its own published build tag.
RUN set -eux; \
    cd /src; \
    printf '%s\n' \
        '#pragma once' \
        '' \
        '#undef MTASA_VERSION_TYPE' \
        '#define MTASA_VERSION_TYPE VERSION_TYPE_UNSTABLE' \
        '#undef MTASA_VERSION_BUILD' \
        "#define MTASA_VERSION_BUILD $(cat /tmp/resolved-build)" \
        '#define MTASA_SKIP_VERSION_CHECKS' \
        > Shared/build_overrides.h

RUN cd /src && /docker-entrypoint.sh --arch=x64 && utils/premake5 install_data

# install_data pulls the network module from MTA's CDN. Replace it with the one
# shipped in the SA:O release asset for this exact tag, so client and server
# use the same module.
RUN set -eux; \
    cd /src; \
    ref="$(cat /tmp/resolved-ref)"; \
    curl -fsSL "https://github.com/Dryxio/san-andreas-online/releases/download/$ref/MTA-Neon-Linux-Server-x64.tar.gz" \
        -o /tmp/sao-server.tar.gz; \
    rm -rf /tmp/sao-asset; \
    mkdir -p /tmp/sao-asset; \
    tar -xzf /tmp/sao-server.tar.gz -C /tmp/sao-asset; \
    cp /tmp/sao-asset/x64/net.so Bin/server/x64/net.so; \
    cp /tmp/sao-asset/x64/net_d.so Bin/server/x64/net_d.so

# Release build carries debug symbols (deathmatch.so ~293MB). Strip before
# packing it into the image and the volume.
RUN cd /src && strip --strip-unneeded Bin/server/mta-server64 Bin/server/x64/*.so

RUN printf '%s-%s\n' "$(cat /tmp/resolved-ref)" "$(cat /tmp/resolved-build)" > /tmp/engine-version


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