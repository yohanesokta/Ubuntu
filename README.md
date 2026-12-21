# GODEKos  /godek-os/

Image container Ubuntu 24.04 (amd64) buat sandbox. Di sini tidak ada systemd. Yang jadi PID 1 dan mengurus service adalah [runit-rs](https://github.com/yohanesokta/runit-rs) versi 0.1.0.

Isinya sudah termasuk SSH (pakai dropbear, port 22) dan beberapa tool dasar: ca-certificates, curl, wget, procps, iproute2, ping, nano, dan tzdata. Timezone-nya Asia/Jakarta, dan folder kerja default-nya `/workspace`.

## Build

```bash
podman build --platform linux/amd64 -t ubuntu-sandbox:latest .
```

Kalau pakai Docker, tinggal ganti `podman` jadi `docker`.


## Menjalankan

```bash
podman run -d --name ubuntu-sandbox -p 2222:22 -e SSH_PASSWORD=changeme ubuntu-sandbox:latest
```

Ganti `changeme` dengan password kamu sendiri. Ada dua environment variable yang bisa dipakai, dua-duanya opsional:

- `SSH_PASSWORD` untuk mengatur password root.
- `SSH_PUBLIC_KEY` untuk menambahkan public key ke `/root/.ssh/authorized_keys`.

Keduanya diterapkan saat service SSH mulai. SSH di sini tidak butuh `chroot`, jadi tetap bisa jalan di lingkungan unprivileged atau proot.

Kalau deploy di Altare, isi seperti ini:

- "The port the app listens on": `22`
- "Kept when the image is redeployed": `/workspace`

## Cek apakah sudah jalan

Cara paling gampang, jalankan script verifikasinya:

```bash
./scripts/verify-init.sh ubuntu-sandbox
```

Atau cek manual:

```bash
podman exec ubuntu-sandbox ps -p 1 -o pid,comm,args
podman exec ubuntu-sandbox runitrs list
podman exec ubuntu-sandbox runitrs status sandbox-heartbeat
```

## Mengelola service

```bash
runitrs list            
runitrs status <nama>   
runitrs start <nama>
runitrs stop <nama>     
```

Belum ada perintah restart, jadi jalankan `stop` lalu `start`.

Untuk menambah service, taruh file `.yaml` atau `.yml` di `/etc/runitrs/services/`. File bernama `example.yaml` atau `example.yml` sengaja dilewati, karena itu cuma template.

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

Catatan: bagian `restart` belum berfungsi otomatis di v0.1.0 (lihat di bawah).

## Keterbatasan runit-rs 0.1.0

Ini hasil dari membaca source code-nya dan mencoba langsung di container.

- `podman stop` atau `docker stop` tidak mematikan service dengan rapi. PID 1 tidak menangani SIGTERM/SIGINT, jadi runtime menunggu sampai timeout lalu memaksa mati dengan SIGKILL (exit code 137).
- Proses zombie tidak dibersihkan.
- Service yang crash tidak di-restart otomatis. Logika restart-nya sudah ada di kode, tapi belum pernah dipanggil oleh daemon.

## Info tambahan

Susunan file di repo:

```text
Dockerfile
.dockerignore
README.md
rootfs/
  etc/runitrs/services/
    example.yaml             # template
    sandbox-heartbeat.yaml   # untuk verifikasi saat startup
  workspace/
scripts/
  verify-init.sh
```

Lokasi penting di dalam container:

- Daemon: `/usr/local/sbin/runitrsd` (`/sbin/init` mengarah ke sini, ada juga symlink `/usr/local/sbin/runit-rs`)
- CLI: `/usr/local/bin/runitrs`
- Socket: `/dev/shm/runitrs.sock`
- Log: `/var/log/runitrs/process_<service>.log`
- Folder service: `/etc/runitrs/services/` (sudah di-hardcode di v0.1.0)