# syntax=docker/dockerfile:1
FROM --platform=linux/amd64 ubuntu:24.04

ARG RUNITRS_VERSION=v0.1.0
ARG RUNITRS_TARGET=x86_64-unknown-linux-gnu
ARG RUNITRS_SHA256=64db4658b51fef219360cd39f62e553a8180238a466d308510c3fa94e9d8b17d

ENV DEBIAN_FRONTEND=noninteractive \
    TZ=Asia/Jakarta \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8

SHELL ["/bin/bash", "-c"]

# Install base utilities and Dropbear SSH server (proot/sandbox compatible, no chroot)
RUN apt-get -o Acquire::Retries=3 update && apt-get -o Acquire::Retries=3 install -y --no-install-recommends \
    ca-certificates \
    curl \
    wget \
    procps \
    iproute2 \
    iputils-ping \
    nano \
    tzdata \
    dropbear-bin \
    && ln -snf "/usr/share/zoneinfo/${TZ}" /etc/localtime \
    && echo "${TZ}" > /etc/timezone \
    && mkdir -p /etc/dropbear \
    && dropbearkey -t ed25519 -f /etc/dropbear/dropbear_ed25519_host_key \
    && dropbearkey -t rsa -s 2048 -f /etc/dropbear/dropbear_rsa_host_key \
    && rm -rf /var/lib/apt/lists/*

# Download and verify official runit-rs release binary from GitHub Releases
RUN set -euo pipefail; \
    ARCHIVE="runitrs-${RUNITRS_VERSION}-${RUNITRS_TARGET}"; \
    URL="https://github.com/yohanesokta/runit-rs/releases/download/${RUNITRS_VERSION}/${ARCHIVE}.tar.gz"; \
    TMP_DIR="$(mktemp -d)"; \
    curl -fsSL "${URL}" -o "${TMP_DIR}/${ARCHIVE}.tar.gz"; \
    echo "${RUNITRS_SHA256}  ${TMP_DIR}/${ARCHIVE}.tar.gz" | sha256sum -c -; \
    tar -xzf "${TMP_DIR}/${ARCHIVE}.tar.gz" -C "${TMP_DIR}"; \
    install -m 0755 "${TMP_DIR}/${ARCHIVE}/runitrsd" /usr/local/sbin/runitrsd; \
    install -m 0755 "${TMP_DIR}/${ARCHIVE}/runitrs" /usr/local/bin/runitrs; \
    ln -sf /usr/local/sbin/runitrsd /usr/local/sbin/runit-rs; \
    ln -sf /usr/local/sbin/runitrsd /sbin/init; \
    rm -rf "${TMP_DIR}"

# Create required directories for runit-rs and user workspace
RUN mkdir -p /etc/runitrs/services /var/log/runitrs /workspace

# Copy rootfs configuration and example services
COPY rootfs/ /
RUN chmod +x /usr/local/bin/sshd-run

WORKDIR /workspace

EXPOSE 22

ENTRYPOINT ["/sbin/init"]
