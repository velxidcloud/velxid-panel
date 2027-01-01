# Velxid Panel (Mode Native — Tanpa Docker)

Panel manajemen server game & bot untuk hosting, dimodifikasi agar berjalan **100% native di Linux tanpa Docker** (baik pada stack panel maupun daemon node), dengan tampilan dan identitas **Velxid Panel** serta seluruh fitur tetap utuh.

## Fitur Utama

- **Dashboard**: ringkasan server, grafik resource live (CPU, RAM, disk), dan toggle *Server saya / Semua pengguna* untuk admin.
- **Server**: buat, edit, nyalakan, mulai ulang, hentikan, paksa berhenti, install ulang, tangguhkan/aktifkan (admin), konsol live interaktif, dan manajer file lengkap (upload, edit, kompres, ekstrak).
- **Node (Native Daemon)**: `velxid-daemon` (Go) menjalankan server langsung sebagai proses Linux terisolasi process-group tanpa Docker, membuka koneksi WebSocket keluar ke panel (aman di belakang NAT).
- **Egg, Nest, dan Lokasi**: impor/ekspor JSON format PTDL_v2 (kompatibel Pterodactyl). Skrip instalasi bergaya Docker (`/mnt/server`, `/home/container`, `apk add`) otomatis disesuaikan ke mode native.
- **API Kompatibel Pterodactyl**: Application API (`PLTA`) dan Client API (`PLTC`) dengan prefix token `velxid_...`.
- **Keamanan**: autentikasi 2FA (TOTP), log audit lengkap, dan pembatasan akses per pengguna.

## Persyaratan (Tanpa Docker)

- VPS Ubuntu 22.04 / 24.04 atau Debian 12 dengan akses root / sudo dan `systemd`.
- PostgreSQL 16, Redis, Node.js 20+, dan Go 1.22+ (semua dipasang otomatis oleh `velxid-install.sh`).
- Untuk node yang menjalankan bot/game: pasang runtime sesuai kebutuhan egg di host node (mis. Node.js 20 untuk bot WhatsApp, OpenJDK 21 untuk Minecraft Java).

## Instalasi Panel (Tanpa Docker)

Ekstrak arsip proyek ke VPS, lalu jalankan installer native:

```bash
chmod +x velxid-install.sh
sudo VELXID_ADMIN_PASSWORD='ganti-password-minimal-12-karakter' bash velxid-install.sh \
  --install --mode caddy --domain panel.velxid.my.id \
  --admin-email admin@velxid.my.id --admin-user admin
```

Pilihan `--mode`:
- `caddy` — memasang Caddy secara native untuk HTTPS otomatis (port 80 & 443).
- `tunnel` — memasang `cloudflared` native dengan env `VELXID_CF_TUNNEL_TOKEN`.
- `none` — panel berjalan di `127.0.0.1:3000` (web) dan `127.0.0.1:4000` (WebSocket gateway `/ws/*`), siap dihubungkan ke Nginx/reverse proxy sendiri.

Setelah selesai, cek status layanan:

```bash
velxid doctor
velxid status
```

## Pasang Node (Tanpa Docker)

1. Buka **Velxid Panel → Admin → Node → Node baru**, lalu isi nama dan lokasi.
2. Salin perintah instalasi yang muncul dan jalankan di VPS node sebagai root:

```bash
curl -fsSL https://panel.velxid.my.id/api/install/node/KODE | sudo bash
```

Daemon berjalan sebagai layanan systemd `velxid-daemon` tanpa membutuhkan Docker.

## Perintah CLI `velxid`

| Perintah | Fungsi |
| --- | --- |
| `velxid status` | Ringkasan layanan systemd panel & status node |
| `velxid logs [layanan] [-f]` | Log `web`, `gateway`, `postgres`, `redis`, `caddy`, `cloudflared`, atau `daemon` |
| `velxid restart [layanan]` | Restart semua atau satu layanan systemd |
| `velxid update` | Bangun ulang dan restart panel dari source |
| `velxid backup [folder]` | Cadangkan database PostgreSQL & `.env` |
| `velxid doctor` | Periksa kesehatan panel dan daemon |
| `velxid uninstall [--purge-data]` | Hapus node daemon & CLI |
