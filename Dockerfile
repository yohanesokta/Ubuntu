# syntax=docker/dockerfile:1
FROM --platform=linux/amd64 alpine:3.21 AS dropbear-builder

ARG DROPBEAR_VERSION=2024.86
RUN apk add --no-cache build-base curl zlib-dev zlib-static \
    && curl -fsSL "https://matt.ucc.asn.au/dropbear/releases/dropbear-${DROPBEAR_VERSION}.tar.bz2" -o /tmp/dropbear.tar.bz2 \
    && tar -xjf /tmp/dropbear.tar.bz2 -C /tmp \
    && cd "/tmp/dropbear-${DROPBEAR_VERSION}" \
    && ./configure --enable-static --disable-pam --disable-lastlog --disable-utmp --disable-utmpx --disable-wtmp --disable-wtmpx \
    && make -j"$(nproc)" PROGRAMS="dropbear dropbearkey" STATIC=1 \
    && strip dropbear dropbearkey \
    && install -Dm 0755 dropbear /usr/local/sbin/dropbear \
    && install -Dm 0755 dropbearkey /usr/local/bin/dropbearkey

FROM --platform=linux/amd64 ubuntu:24.04

ARG RUNITRS_VERSION=v1.0.1
ARG RUNITRS_TARGET=x86_64-unknown-linux-gnu
ARG RUNITRS_SHA256=7df1d11680b307493489cef868af89627e23a634e4f0a370278b375dd6d51728

ENV DEBIAN_FRONTEND=noninteractive \
    TZ=Asia/Jakarta \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8

SHELL ["/bin/bash", "-c"]

# Install base utilities without systemd or other init systems
RUN apt-get -o Acquire::Retries=3 update && apt-get -o Acquire::Retries=3 install -y --no-install-recommends \
    ca-certificates \
    curl \
    wget \
    procps \
    iproute2 \
    iputils-ping \
    nano \
    tzdata \
    figlet \
    lolcat \
    && ln -snf "/usr/share/zoneinfo/${TZ}" /etc/localtime \
    && echo "${TZ}" > /etc/timezone \
    && rm -rf /var/lib/apt/lists/*


RUN dpkg-divert --add --rename --divert /usr/lib/os-release.ubuntu /usr/lib/os-release

COPY <<"EOF" /usr/lib/os-release
PRETTY_NAME="GodekOs 1.0"
NAME="GodekOs"
VERSION_ID="24.04"
VERSION="1.0 (noble)"
VERSION_CODENAME=noble
ID=GodekOs
ID_LIKE="ubuntu debian"
UBUNTU_CODENAME=noble
HOME_URL="https://example.com/"
EOF

COPY <<"EOF" /etc/lsb-release
DISTRIB_ID=GodekOs
DISTRIB_RELEASE=1.0
DISTRIB_CODENAME=noble
DISTRIB_DESCRIPTION="GodekOs 1.0"
EOF

COPY <<"EOF" /etc/profile.d/00-GodekOs.sh
case $- in
  *i*)
    if [ -t 1 ]; then
      clear
      echo
      figlet -f block "GodekOs" | /usr/games/lolcat -t
      echo
    fi
    ;;
esac
EOF

RUN echo "GodekOs 1.0 \n \l" > /etc/issue \
    && echo "GodekOs 1.0" > /etc/issue.net \
    && rm -f /etc/legal /etc/update-motd.d/* \
    && : > /etc/motd

# Install static dropbear (zero glibc/ld.so dependency for proot compatibility)
COPY --from=dropbear-builder /usr/local/sbin/dropbear /usr/sbin/dropbear
COPY --from=dropbear-builder /usr/local/bin/dropbearkey /usr/bin/dropbearkey
RUN mkdir -p /etc/dropbear \
    && dropbearkey -t ed25519 -f /etc/dropbear/dropbear_ed25519_host_key \
    && dropbearkey -t rsa -s 2048 -f /etc/dropbear/dropbear_rsa_host_key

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
