# ubuntu-sandbox

Custom Ubuntu 24.04 (`linux/amd64`) sandbox container image using [`runit-rs`](https://github.com/yohanesokta/runit-rs) (`v0.1.0`) as PID 1 (`/sbin/init`) and primary service manager.

## Architecture

- **Base OS**: `ubuntu:24.04` (`linux/amd64`), no `systemd` or other init/service managers installed.
- **PID 1**: `/sbin/init` -> `/usr/local/sbin/runitrsd` (also symlinked at `/usr/local/sbin/runit-rs`).
- **CLI**: `/usr/local/bin/runitrs` (communicates with `runitrsd` over `/dev/shm/runitrs.sock`).
- **Service Definitions**: `/etc/runitrs/services/*.yaml` (hardcoded `SERVICE_PATH` in `runit-rs` `v0.1.0`).
- **Logs**: `/var/log/runitrs/process_<service>.log`.
- **Workspace**: `/workspace` (default `WORKDIR`).
- **SSH**: `dropbear` (`dropbear-bin`) managed by `runit-rs` (`sshd.yaml`), listening on port `22` (`EXPOSE 22`). Compatible with unprivileged/proot environments (no `chroot` required).
- **Timezone**: `Asia/Jakarta` (`TZ=Asia/Jakarta`).
- **Included Utilities**: `ca-certificates`, `curl`, `wget`, `procps`, `iproute2`, `iputils-ping`, `nano`, `tzdata`, `dropbear-bin`.

## Project Structure

```text
.
├── Dockerfile
├── .dockerignore
├── README.md
├── rootfs/
│   ├── etc/
│   │   └── runitrs/
│   │       └── services/
│   │           ├── example.yaml            # Template (skipped by runitrsd)
│   │           └── sandbox-heartbeat.yaml  # Startup verification service
│   └── workspace/
└── scripts/
    └── verify-init.sh
```

## Build

Using Podman:

```bash
podman build --platform linux/amd64 -t ubuntu-sandbox:latest .
```

Using Docker:

```bash
docker build --platform linux/amd64 -t ubuntu-sandbox:latest .
```

The `Dockerfile` downloads `runitrs-v0.1.0-x86_64-unknown-linux-gnu.tar.gz` from official GitHub Releases and verifies its SHA256 checksum (`64db4658b51fef219360cd39f62e553a8180238a466d308510c3fa94e9d8b17d`).

## Run & Verify

Start the container (with SSH port `22` published and optional `SSH_PASSWORD` / `SSH_PUBLIC_KEY`):

```bash
podman run -d --name ubuntu-sandbox -p 2222:22 -e SSH_PASSWORD=changeme ubuntu-sandbox:latest
```

### SSH Access & Altare Configuration

- **Exposed Port**: `22` (isi `22` pada field *"The port the app listens on"* di Altare).
- **Persistent Path**: `/workspace` (isi `/workspace` pada field *"Kept when the image is redeployed"* di Altare).
- **Environment Variables**:
  - `SSH_PASSWORD`: mengatur password user `root` saat `sshd` mulai.
  - `SSH_PUBLIC_KEY`: menambahkan public key ke `/root/.ssh/authorized_keys` saat `sshd` mulai.

Run the verification script:

```bash
./scripts/verify-init.sh ubuntu-sandbox
```

Manual checks:

```bash
podman exec ubuntu-sandbox ps -p 1 -o pid,comm,args
podman exec ubuntu-sandbox runitrs list
podman exec ubuntu-sandbox runitrs status sandbox-heartbeat
```

## Service Management

`runit-rs` (`v0.1.0`) supports the following CLI commands:

- `runitrs list` — list all configured and active services.
- `runitrs status <name>` — show service state, PID, uptime, retries, and recent log lines.
- `runitrs start <name>` — start a service.
- `runitrs stop <name>` — stop a running service (sends `SIGTERM` to process group, then `SIGKILL` after 5s).
- Restarting a service is done by running `runitrs stop <name>` followed by `runitrs start <name>`.

### Service YAML Format

Place `.yaml` or `.yml` files in `/etc/runitrs/services/`. Note that `runitrsd` intentionally skips files named `example.yaml` / `example.yml`.

```yaml
version: 1

service:
  name: my-service
  startup: true

process:
  command: /bin/bash
  args:
    - -c
    - "echo hello; sleep infinity"
  working_directory: /workspace
  environment:
    - KEY=VALUE

restart:
  policy: on-failure   # never | always | on-failure
  delay: 3s
  max_retries: 5
```

## `runit-rs` `v0.1.0` PID 1 & Lifecycle Notes

Based on inspection of `runit-rs` `v0.1.0` (`src/bin/runitrsd.rs`, `src/process/unixsock.rs`, `src/process/manager.rs`) and container testing:

- **Supported**:
  - Runs in the foreground as PID 1 (`/sbin/init` -> `/usr/local/sbin/runitrsd`), keeping the container alive.
  - Auto-starts services with `startup: true` on boot.
  - Manages service `start`, `stop` (`SIGTERM` -> `SIGKILL` to process group `-pid`), `status`, and `list` over `/dev/shm/runitrs.sock`.
- **Not yet supported in `v0.1.0`**:
  - **SIGTERM / SIGINT handling in PID 1**: `runitrsd` does not register a `SIGTERM` or `SIGINT` handler. Sending `SIGTERM` via `podman stop` / `docker stop` results in the runtime waiting for its stop timeout and falling back to `SIGKILL` (exit code `137`) rather than performing a graceful shutdown of child services.
  - **Zombie process reaping (`SIGCHLD`)**: `runitrsd` does not run a `SIGCHLD` / `waitpid(-1, WNOHANG)` reaper loop for orphaned processes reparented to PID 1.
  - **Background auto-restart supervision**: Although `ProcessManager::tick()` implements restart policy logic in `manager.rs`, `runitrsd` (`unixsock.rs`) does not spawn a periodic `tick()` loop, so crashed services are not automatically restarted by the daemon in `v0.1.0`.
