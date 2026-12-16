#!/usr/bin/env bash
set -euo pipefail

CONTAINER_NAME="${1:-ubuntu-sandbox}"
RUNTIME="${CONTAINER_RUNTIME:-}"

if [ -z "${RUNTIME}" ]; then
    if command -v podman >/dev/null 2>&1; then
        RUNTIME="podman"
    elif command -v docker >/dev/null 2>&1; then
        RUNTIME="docker"
    else
        echo "Error: neither podman nor docker found in PATH." >&2
        exit 1
    fi
fi

echo "Using container runtime: ${RUNTIME}"
echo "Target container: ${CONTAINER_NAME}"
echo ""

echo "1. Checking PID 1..."
PID1_INFO="$("${RUNTIME}" exec "${CONTAINER_NAME}" ps -p 1 -o pid=,comm=,args=)"
echo "   ${PID1_INFO}"
if ! echo "${PID1_INFO}" | grep -qE "runitrsd|/sbin/init"; then
    echo "FAIL: PID 1 is not runitrsd (/sbin/init)" >&2
    exit 1
fi
echo "   PASS: PID 1 is runit-rs (runitrsd)"
echo ""

echo "2. Checking that systemd is not installed or running..."
if "${RUNTIME}" exec "${CONTAINER_NAME}" pgrep -x systemd >/dev/null 2>&1; then
    echo "FAIL: systemd process detected!" >&2
    exit 1
fi
echo "   PASS: No systemd running"
echo ""

echo "3. Checking /sbin/init symlink and binaries..."
"${RUNTIME}" exec "${CONTAINER_NAME}" ls -l /sbin/init /usr/local/sbin/runitrsd /usr/local/bin/runitrs
echo ""

echo "4. Checking runitrs service list..."
"${RUNTIME}" exec "${CONTAINER_NAME}" runitrs list
echo ""

echo "5. Checking sandbox-heartbeat service status..."
"${RUNTIME}" exec "${CONTAINER_NAME}" runitrs status sandbox-heartbeat
echo ""

echo "6. Testing service stop & start lifecycle..."
"${RUNTIME}" exec "${CONTAINER_NAME}" runitrs stop sandbox-heartbeat
"${RUNTIME}" exec "${CONTAINER_NAME}" runitrs start sandbox-heartbeat
sleep 1
"${RUNTIME}" exec "${CONTAINER_NAME}" runitrs status sandbox-heartbeat
echo ""

echo "7. Checking sshd service and port 22..."
"${RUNTIME}" exec "${CONTAINER_NAME}" runitrs status sshd
"${RUNTIME}" exec "${CONTAINER_NAME}" ss -tlnp | grep -E ':22\b'
echo "   PASS: sshd is listening on port 22"
echo ""

echo "8. Checking timezone and workspace..."
"${RUNTIME}" exec "${CONTAINER_NAME}" bash -c 'echo "TZ=$TZ ($(date))"; test -d /workspace && echo "/workspace exists"'
echo ""

echo "All checks passed!"
