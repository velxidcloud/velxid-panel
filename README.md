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

## Instalasi Cepat (1 Baris)

Jalankan perintah berikut sebagai `root` di VPS Ubuntu/Debian:

```bash
bash <(curl -fsSL [https://raw.githubusercontent.com/Velxidcloud/velxid-panel/main/install.sh](https://raw.githubusercontent.com/Velxidcloud/velxid-panel/main/install.sh))
```

Pilih menu **1**, lalu masukkan:
1. **Domain panel** (mis. `panel.domain.com`)
2. **Cloudflare API Token** (izin: *Account → Cloudflare Tunnel → Edit*, *Zone → Zone → Read*, *Zone → DNS → Edit*) — Tunnel, Public Hostname (`1 app` ke `:3000`), dan DNS CNAME akan dibuat otomatis.

Email dan password admin otomatis dibuatkan serta ditampilkan di akhir instalasi, lengkap dengan **Local Node** (`velxid-daemon`) yang langsung online.

## Fitur Utama

- **100% Tanpa Docker & Tanpa systemd** — mendukung VPS NAT/container via supervisor ringan `velxid-svc`.
- **1 Port Terpadu (`:3000`)** — Web Panel dan WebSocket konsol real-time berjalan di satu pintu masuk.
- **File Manager (hingga 64 MB)** — unggah, ekstrak, dan edit file langsung dari browser.
- **CLI Bawaan:**

```bash
velxid doctor    # cek kesehatan semua layanan
velxid status    # lihat status panel & node
velxid logs      # lihat log layanan
velxid restart   # restart panel
velxid backup    # cadangkan database & .env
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
