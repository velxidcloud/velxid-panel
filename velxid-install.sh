#!/usr/bin/env bash
# velxid-install.sh — Installer Final Native Velxid Panel (100% Tanpa Docker)
# Satu port terpadu (:3000 untuk Web + WebSocket), auto Cloudflare API Tunnel + DNS, auto Node lokal.
# Mendukung VPS dengan systemd MAUPUN VPS NAT/container tanpa systemd.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="${VELXID_DIR:-/opt/velxid}"
OPT_MODE=""
OPT_DOMAIN=""
OPT_EMAIL=""
OPT_USER="admin"
OPT_PASS="${VELXID_ADMIN_PASSWORD:-}"
OPT_CF_TOKEN="${VELXID_CF_TUNNEL_TOKEN:-}"
OPT_CF_API_TOKEN="${VELXID_CF_API_TOKEN:-}"
OPT_LOCAL_NODE=1
OPT_ACTION="install"
OPT_PURGE=0

export LC_ALL=C.UTF-8 2>/dev/null || export LC_ALL=C
export LANG=C.UTF-8 2>/dev/null || export LANG=C

if [[ -t 1 ]]; then
  C_RED=$'\033[31m'; C_GRN=$'\033[32m'; C_YEL=$'\033[33m'; C_BLU=$'\033[34m'; C_OFF=$'\033[0m'
else
  C_RED=""; C_GRN=""; C_YEL=""; C_BLU=""; C_OFF=""
fi
info() { printf '%s[velxid]%s %s\n' "$C_BLU" "$C_OFF" "$*"; }
ok()   { printf '%s[ ok ]%s %s\n' "$C_GRN" "$C_OFF" "$*"; }
warn() { printf '%s[warn]%s %s\n' "$C_YEL" "$C_OFF" "$*"; }
die()  { printf '%s[gagal]%s %s\n' "$C_RED" "$C_OFF" "$*" >&2; exit 1; }

HAS_SYSTEMD=0
if [[ -d /run/systemd/system ]] && command -v systemctl >/dev/null 2>&1 && systemctl list-units >/dev/null 2>&1; then
  HAS_SYSTEMD=1
fi

svc_start_sys() {
  local name="$1"
  if [[ "$HAS_SYSTEMD" -eq 1 ]]; then
    systemctl enable --now "$name"
  else
    service "$name" start >/dev/null 2>&1 || "/etc/init.d/$name" start
  fi
}

svc_restart_sys() {
  local name="$1"
  if [[ "$HAS_SYSTEMD" -eq 1 ]]; then
    systemctl restart "$name"
  else
    service "$name" restart >/dev/null 2>&1 || "/etc/init.d/$name" restart
  fi
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dir)            ROOT="$2"; shift 2 ;;
    --mode)           OPT_MODE="$2"; shift 2 ;;
    --domain)         OPT_DOMAIN="$2"; shift 2 ;;
    --cf-token)       OPT_CF_TOKEN="$2"; shift 2 ;;
    --cf-api-token)   OPT_CF_API_TOKEN="$2"; shift 2 ;;
    --admin-email)    OPT_EMAIL="$2"; shift 2 ;;
    --admin-user)     OPT_USER="$2"; shift 2 ;;
    --admin-password) OPT_PASS="$2"; shift 2 ;;
    --no-local-node)  OPT_LOCAL_NODE=0; shift ;;
    --install)        OPT_ACTION="install"; shift ;;
    --uninstall)      OPT_ACTION="uninstall"; shift ;;
    --purge-data)     OPT_PURGE=1; shift ;;
    --yes|-y)         shift ;;
    -h|--help)
      echo "Pemakaian: sudo bash velxid-install.sh [opsi]"
      echo "  --domain FQDN          domain panel, mis. panel.domain.com"
      echo "  --cf-api-token TOKEN   Cloudflare API Token (otomatis buat Tunnel + Route + DNS CNAME)"
      echo "  --cf-token TOKEN       Cloudflare Tunnel Token (konektor tunnel saja)"
      echo "  --mode M               tunnel | caddy | none"
      echo "  --admin-email EMAIL    email admin panel"
      echo "  --admin-user NAMA      username admin (default: admin)"
      echo "  --admin-password PASS  password admin (min. 12 karakter)"
      echo "  --no-local-node        jangan pasang node lokal otomatis"
      echo "  --dir FOLDER           folder instalasi (default: /opt/velxid)"
      echo "  --uninstall            hapus layanan Velxid Panel"
      echo "  --purge-data           hapus juga database & /var/lib/velxid saat uninstall"
      exit 0 ;;
    *) die "Argumen tidak dikenal: $1 (coba --help)" ;;
  esac
done

[[ "$(id -u)" -eq 0 ]] || die "Jalankan installer ini sebagai root (gunakan sudo)."

do_uninstall() {
  info "Menghapus layanan Velxid Panel ..."
  if [[ "$HAS_SYSTEMD" -eq 1 ]]; then
    for s in velxid-web velxid-gateway velxid-daemon velxid-cloudflared; do
      systemctl disable --now "$s" 2>/dev/null || true
      rm -f "/etc/systemd/system/$s.service"
    done
    systemctl daemon-reload
  else
    for s in velxid-web velxid-gateway velxid-daemon velxid-cloudflared velxid-caddy; do
      /usr/local/bin/velxid-svc stop "$s" 2>/dev/null || true
    done
  fi
  rm -f /usr/local/bin/velxid /usr/local/bin/velxid-daemon /usr/local/bin/velxid-svc
  pkill -f "next-server" 2>/dev/null || true
  pkill -f "next start" 2>/dev/null || true
  pkill -f "apps/gateway/dist/index.mjs" 2>/dev/null || true
  rm -rf /run/velxid
  if [[ "$OPT_PURGE" -eq 1 ]]; then
    rm -rf "$ROOT" /etc/velxid /var/lib/velxid /var/log/velxid
    su - postgres -c "psql -c \"DROP DATABASE IF EXISTS velxid; DROP USER IF EXISTS velxid;\"" 2>/dev/null || true
    warn "Seluruh data panel dan database telah dihapus."
  fi
  ok "Velxid Panel berhasil di-uninstall."
  exit 0
}

[[ "$OPT_ACTION" == "uninstall" ]] && do_uninstall

echo ""
echo "  VELXID PANEL — Installer Native (Tanpa Docker)"
echo "  ----------------------------------------------"
if [[ "$HAS_SYSTEMD" -eq 1 ]]; then
  info "Init system: systemd"
else
  info "Init system: non-systemd (mode background velxid-svc)"
fi

EXISTING_ENV=0
if [[ -f "$ROOT/.env" ]]; then
  EXISTING_ENV=1
  set -a; source "$ROOT/.env"; set +a
  [[ -z "$OPT_DOMAIN" && -n "${DOMAIN:-}" ]] && OPT_DOMAIN="$DOMAIN"
  [[ -z "$OPT_CF_TOKEN" && -z "$OPT_CF_API_TOKEN" && -n "${CF_TUNNEL_TOKEN:-}" ]] && OPT_CF_TOKEN="$CF_TUNNEL_TOKEN"
  [[ -z "$OPT_EMAIL" && -n "${ACME_EMAIL:-}" ]] && OPT_EMAIL="$ACME_EMAIL"
  info "Instalasi lama terdeteksi di $ROOT — memperbarui aplikasi & tampilan tanpa menghapus data."
fi

# 1. Input interaktif singkat
if [[ -z "$OPT_DOMAIN" ]]; then
  read -rp "Domain panel (mis. panel.domain.com): " OPT_DOMAIN
fi
OPT_DOMAIN="${OPT_DOMAIN#https://}"
OPT_DOMAIN="${OPT_DOMAIN#http://}"
OPT_DOMAIN="${OPT_DOMAIN%%/*}"
[[ -n "$OPT_DOMAIN" ]] || die "Domain tidak boleh kosong."

if [[ -z "$OPT_CF_API_TOKEN" && -z "$OPT_CF_TOKEN" && -z "$OPT_MODE" ]]; then
  echo "  Tips: Masukkan Cloudflare API Token (izin: Tunnel Edit + DNS Edit) agar"
  echo "        Tunnel, Public Hostname, dan DNS CNAME dibuat 100% OTOMATIS."
  read -rp "Cloudflare API Token / Tunnel Token (kosongkan jika tanpa tunnel): " RAW_CF_INPUT
  if [[ -n "$RAW_CF_INPUT" ]]; then
    if [[ "${#RAW_CF_INPUT}" -gt 80 ]]; then
      OPT_CF_TOKEN="$RAW_CF_INPUT"
    else
      OPT_CF_API_TOKEN="$RAW_CF_INPUT"
    fi
  fi
fi

# Auto-deteksi jika user memasukkan API Token pendek ke --cf-token
if [[ -n "$OPT_CF_TOKEN" && "${#OPT_CF_TOKEN}" -le 80 && -z "$OPT_CF_API_TOKEN" ]]; then
  OPT_CF_API_TOKEN="$OPT_CF_TOKEN"
  OPT_CF_TOKEN=""
fi

if [[ -z "$OPT_MODE" ]]; then
  if [[ -n "$OPT_CF_API_TOKEN" || -n "$OPT_CF_TOKEN" ]]; then
    OPT_MODE="tunnel"
  else
    OPT_MODE="none"
  fi
fi

AUTO_GEN_PASS=0
if [[ "$EXISTING_ENV" -eq 0 ]]; then
  if [[ -z "$OPT_EMAIL" ]]; then
    OPT_EMAIL="admin@${OPT_DOMAIN}"
    info "Email admin otomatis: ${OPT_EMAIL}"
  fi
  if [[ -z "$OPT_PASS" ]]; then
    OPT_PASS="Velxid-$(openssl rand -hex 6)"
    AUTO_GEN_PASS=1
    info "Password admin dibuat otomatis (ditampilkan di akhir instalasi)."
  fi
  [[ "${#OPT_PASS}" -ge 12 ]] || die "Password admin harus minimal 12 karakter."
fi

# 2. Pasang paket sistem native (TANPA DOCKER)
info "Memasang dependensi native (PostgreSQL, Redis, Node.js 20, Go) ..."
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq curl gnupg ca-certificates lsb-release git jq unzip tar build-essential openssl postgresql postgresql-contrib redis-server

if ! command -v node >/dev/null 2>&1 || [[ "$(node -v | tr -d 'v' | cut -d. -f1)" -lt 20 ]]; then
  info "Memasang Node.js 20 LTS ..."
  curl -fsSL https://deb.nodesource.com/setup_20.x | bash -
  apt-get install -y -qq nodejs
fi

if ! command -v go >/dev/null 2>&1; then
  info "Memasang Go untuk kompilasi velxid-daemon ..."
  apt-get install -y -qq golang-go
fi

svc_start_sys postgresql
svc_start_sys redis-server

# 3. Salin source ke ROOT (jaga .env lama)
if [[ "$SCRIPT_DIR" != "$ROOT" ]]; then
  info "Menyalin kode Velxid Panel ke $ROOT ..."
  mkdir -p "$ROOT"
  if [[ -f "$ROOT/.env" ]]; then
    cp -a "$ROOT/.env" /tmp/.velxid-env-backup.$$
  fi
  cp -a "$SCRIPT_DIR"/. "$ROOT"/
  if [[ -f /tmp/.velxid-env-backup.$$ ]]; then
    mv /tmp/.velxid-env-backup.$$ "$ROOT/.env"
  fi
fi
cd "$ROOT"

# 4. Siapkan / perbarui .env (arsitektur 1 port terpadu: :3000 untuk Web + WebSocket)
set_env_kv() {
  local key="$1" val="$2" file="$3"
  if grep -q "^${key}=" "$file"; then
    sed -i "s|^${key}=.*|${key}=${val}|" "$file"
  else
    echo "${key}=${val}" >> "$file"
  fi
}

if [[ "$EXISTING_ENV" -eq 0 ]]; then
  PG_PASS="$(openssl rand -hex 20)"
  RD_PASS="$(openssl rand -hex 20)"
  AUTH_SEC="$(openssl rand -hex 32)"
  ENC_KEY="$(openssl rand -hex 32)"
  WS_SEC="$(openssl rand -hex 32)"
  SCHEME="https"
  [[ "$OPT_DOMAIN" == "localhost" || "$OPT_DOMAIN" == "127.0.0.1" ]] && SCHEME="http"

  info "Mengonfigurasi database PostgreSQL 'velxid' ..."
  su - postgres -c "psql -tc \"SELECT 1 FROM pg_roles WHERE rolname='velxid'\" | grep -q 1 || psql -c \"CREATE USER velxid WITH PASSWORD '$PG_PASS';\""
  su - postgres -c "psql -c \"ALTER USER velxid WITH PASSWORD '$PG_PASS';\""
  su - postgres -c "psql -tc \"SELECT 1 FROM pg_database WHERE datname='velxid'\" | grep -q 1 || psql -c \"CREATE DATABASE velxid OWNER velxid;\""

  info "Mengonfigurasi password Redis lokal ..."
  if [[ -f /etc/redis/redis.conf ]]; then
    sed -i '/^requirepass /d' /etc/redis/redis.conf
    echo "requirepass $RD_PASS" >> /etc/redis/redis.conf
    svc_restart_sys redis-server
  fi

  umask 077
  cat > "$ROOT/.env" <<EOF
NODE_ENV=production
APP_URL=${SCHEME}://${OPT_DOMAIN}
DOMAIN=${OPT_DOMAIN}
ACME_EMAIL=${OPT_EMAIL}
POSTGRES_PASSWORD=${PG_PASS}
DATABASE_URL=postgresql://velxid:${PG_PASS}@127.0.0.1:5432/velxid
REDIS_PASSWORD=${RD_PASS}
REDIS_URL=redis://:${RD_PASS}@127.0.0.1:6379
AUTH_SECRET=${AUTH_SEC}
ENCRYPTION_KEY=${ENC_KEY}
WS_JWT_SECRET=${WS_SEC}
WEB_BIND=127.0.0.1
WEB_PORT=3001
GATEWAY_PORT=3000
WEB_UPSTREAM=http://127.0.0.1:3001
DAEMON_BIN_DIR=${ROOT}/daemon-bin
ALLOW_REGISTRATION=false
TRUST_PROXY_HOPS=1
CF_TUNNEL_TOKEN=${OPT_CF_TOKEN}
EOF
  umask 022
  ok ".env berhasil dibuat di $ROOT/.env"
else
  SCHEME="https"
  [[ "$OPT_DOMAIN" == "localhost" || "$OPT_DOMAIN" == "127.0.0.1" ]] && SCHEME="http"
  set_env_kv "DOMAIN" "$OPT_DOMAIN" "$ROOT/.env"
  set_env_kv "APP_URL" "${SCHEME}://${OPT_DOMAIN}" "$ROOT/.env"
  set_env_kv "WEB_PORT" "3001" "$ROOT/.env"
  set_env_kv "GATEWAY_PORT" "3000" "$ROOT/.env"
  set_env_kv "WEB_UPSTREAM" "http://127.0.0.1:3001" "$ROOT/.env"
  if [[ -n "$OPT_CF_TOKEN" ]]; then
    set_env_kv "CF_TUNNEL_TOKEN" "$OPT_CF_TOKEN" "$ROOT/.env"
  fi
  ok ".env diperbarui ke mode 1-port terpadu (:3000)."
fi

set -a; source "$ROOT/.env"; set +a

# 5. Install dependensi Node.js, skema DB, seed egg, dan build web + gateway
info "Memasang dependensi npm & membangun Velxid Panel ..."
npm install --include=dev
npm run db:generate
npx prisma db push --schema packages/db/prisma/schema.prisma --skip-generate
node apps/web/scripts/seed.mjs
npm run build -w @velxid/web
npm run build -w @velxid/gateway

# 6. Build binary velxid-daemon (amd64 & arm64)
info "Membangun binary velxid-daemon (linux/amd64 & linux/arm64) ..."
mkdir -p "$ROOT/daemon-bin"
(
  cd "$ROOT/daemon"
  CGO_ENABLED=0 GOOS=linux GOARCH=amd64 go build -trimpath -ldflags="-s -w" -o "$ROOT/daemon-bin/velxid-daemon-linux-amd64" ./cmd/velxid-daemon
  CGO_ENABLED=0 GOOS=linux GOARCH=arm64 go build -trimpath -ldflags="-s -w" -o "$ROOT/daemon-bin/velxid-daemon-linux-arm64" ./cmd/velxid-daemon
)
ok "Binary velxid-daemon siap di $ROOT/daemon-bin"

# 7. Buat akun admin
if [[ -n "$OPT_EMAIL" && -n "$OPT_PASS" ]]; then
  info "Menyiapkan akun admin ($OPT_USER / $OPT_EMAIL) ..."
  VELXID_ADMIN_EMAIL="$OPT_EMAIL" VELXID_ADMIN_USER="$OPT_USER" VELXID_ADMIN_PASSWORD="$OPT_PASS" \
    node apps/web/scripts/create-admin.mjs || true
fi

# 8. Pasang supervisor non-systemd (/usr/local/bin/velxid-svc) & CLI (/usr/local/bin/velxid)
mkdir -p /run/velxid /var/log/velxid /var/lib/velxid /etc/velxid
cat > /usr/local/bin/velxid-svc <<'SVCEOF'
#!/usr/bin/env bash
set -uo pipefail
RUN_DIR="/run/velxid"
LOG_DIR="/var/log/velxid"
PANEL_DIR="@@PANEL_DIR@@"
mkdir -p "$RUN_DIR" "$LOG_DIR"

cmd_for() {
  case "$1" in
    velxid-web)
      echo "cd '$PANEL_DIR/apps/web' && set -a && source '$PANEL_DIR/.env' && set +a && PORT=\${WEB_PORT:-3001} HOSTNAME=\${WEB_BIND:-127.0.0.1} exec npx next start -H \${WEB_BIND:-127.0.0.1} -p \${WEB_PORT:-3001}" ;;
    velxid-gateway)
      echo "cd '$PANEL_DIR/apps/gateway' && set -a && source '$PANEL_DIR/.env' && set +a && PORT=\${GATEWAY_PORT:-3000} exec node '$PANEL_DIR/apps/gateway/dist/index.mjs'" ;;
    velxid-cloudflared)
      echo "set -a && source '$PANEL_DIR/.env' && set +a && exec /usr/local/bin/cloudflared tunnel --no-autoupdate run --token \"\$CF_TUNNEL_TOKEN\"" ;;
    velxid-caddy)
      echo "set -a && source '$PANEL_DIR/.env' && set +a && exec caddy run --config /etc/caddy/Caddyfile --adapter caddyfile" ;;
    velxid-daemon)
      echo "exec /usr/local/bin/velxid-daemon --config /etc/velxid/daemon.json" ;;
    *) return 1 ;;
  esac
}

is_running() {
  local pf="$RUN_DIR/$1.pid"
  [[ -f "$pf" ]] || return 1
  local pid; pid="$(cat "$pf" 2>/dev/null || true)"
  [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null
}

do_stop() {
  local svc="$1"
  local pf="$RUN_DIR/$svc.pid"
  local cpf="$RUN_DIR/$svc.child.pid"
  if [[ -f "$pf" ]]; then
    local pid; pid="$(cat "$pf" 2>/dev/null || true)"
    [[ -n "$pid" ]] && kill "$pid" 2>/dev/null || true
    rm -f "$pf"
  fi
  if [[ -f "$cpf" ]]; then
    local cpid; cpid="$(cat "$cpf" 2>/dev/null || true)"
    [[ -n "$cpid" ]] && kill -- -"$cpid" 2>/dev/null || kill "$cpid" 2>/dev/null || true
    rm -f "$cpf"
  fi
}

do_start() {
  local svc="$1"
  local runcmd; runcmd="$(cmd_for "$svc")" || { echo "Layanan tidak dikenal: $svc" >&2; exit 1; }
  if is_running "$svc"; then
    return 0
  fi
  local logf="$LOG_DIR/$svc.log"
  local pf="$RUN_DIR/$svc.pid"
  local cpf="$RUN_DIR/$svc.child.pid"
  nohup bash -c "
    trap 'if [ -f \"$cpf\" ]; then kill \$(cat \"$cpf\") 2>/dev/null || true; fi; exit 0' TERM INT
    while true; do
      bash -c $(printf '%q' "$runcmd") >> '$logf' 2>&1 &
      cpid=\$!
      echo \$cpid > '$cpf'
      wait \$cpid
      sleep 5
    done
  " >/dev/null 2>&1 &
  echo $! > "$pf"
  sleep 1
}

action="${1:-}"; svc="${2:-}"
case "$action" in
  start) do_start "$svc" ;;
  stop) do_stop "$svc" ;;
  restart) do_stop "$svc"; sleep 1; do_start "$svc" ;;
  status)
    if is_running "$svc"; then echo "active"; exit 0; else echo "inactive"; exit 3; fi ;;
  *) echo "Pemakaian: velxid-svc {start|stop|restart|status} <layanan>" >&2; exit 1 ;;
esac
SVCEOF
sed -i "s|@@PANEL_DIR@@|$ROOT|g" /usr/local/bin/velxid-svc
chmod 755 /usr/local/bin/velxid-svc

sed "s|@@PANEL_DIR@@|$ROOT|g" "$ROOT/apps/web/public/velxid-cli.sh" > /usr/local/bin/velxid
chmod 755 /usr/local/bin/velxid

# 9. Mode publik (Cloudflare Tunnel full-auto via API / Caddy)
if [[ "$OPT_MODE" == "caddy" ]]; then
  if ! command -v caddy >/dev/null 2>&1; then
    info "Memasang Caddy native ..."
    apt-get install -y -qq debian-keyring debian-archive-keyring apt-transport-https
    curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/gpg.key' | gpg --dearmor -o /usr/share/keyrings/caddy-stable-archive-keyring.gpg
    curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/debian.deb.txt' | tee /etc/apt/sources.list.d/caddy-stable.list >/dev/null
    apt-get update -qq && apt-get install -y -qq caddy
  fi
  cp "$ROOT/deploy/caddy/Caddyfile" /etc/caddy/Caddyfile
  if [[ "$HAS_SYSTEMD" -eq 1 ]]; then
    mkdir -p /etc/systemd/system/caddy.service.d
    printf '[Service]\nEnvironmentFile=%s/.env\n' "$ROOT" > /etc/systemd/system/caddy.service.d/velxid.conf
    systemctl enable --now caddy
    systemctl reload caddy || systemctl restart caddy
  else
    /usr/local/bin/velxid-svc restart velxid-caddy
  fi
elif [[ "$OPT_MODE" == "tunnel" ]]; then
  if [[ -n "$OPT_CF_API_TOKEN" ]]; then
    info "Menyiapkan Cloudflare Tunnel, Public Hostname (${OPT_DOMAIN} -> :3000), & DNS CNAME otomatis ..."
    CF_OUT="$(node "$ROOT/apps/web/scripts/cf-auto-tunnel.mjs" "$OPT_DOMAIN" "$OPT_CF_API_TOKEN" "http://127.0.0.1:3000")"
    CF_TUNNEL_TOKEN="$(printf '%s\n' "$CF_OUT" | sed -n 's/^CF_TUNNEL_TOKEN=//p' | tail -n 1)"
    [[ -n "$CF_TUNNEL_TOKEN" ]] || die "Gagal mendapatkan CF_TUNNEL_TOKEN dari Cloudflare API."
    set_env_kv "CF_TUNNEL_TOKEN" "$CF_TUNNEL_TOKEN" "$ROOT/.env"
    ok "Tunnel, Public Hostname (1 app), & DNS CNAME untuk ${OPT_DOMAIN} aktif otomatis!"
  fi
  [[ -n "${CF_TUNNEL_TOKEN:-}" ]] || die "Mode tunnel membutuhkan Cloudflare API Token atau Tunnel Token."
  if ! command -v cloudflared >/dev/null 2>&1; then
    case "$(uname -m)" in
      x86_64|amd64) CF_ARCH="amd64" ;;
      aarch64|arm64) CF_ARCH="arm64" ;;
      *) die "Arsitektur $(uname -m) tidak didukung untuk cloudflared otomatis." ;;
    esac
    info "Memasang cloudflared native ($CF_ARCH) ..."
    curl -fsSL "https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-${CF_ARCH}" -o /usr/local/bin/cloudflared
    chmod 755 /usr/local/bin/cloudflared
  fi
  if [[ "$HAS_SYSTEMD" -eq 1 ]]; then
    cat > /etc/systemd/system/velxid-cloudflared.service <<EOF
[Unit]
Description=Velxid Panel Cloudflare Tunnel
After=network-online.target velxid-web.service velxid-gateway.service
Wants=network-online.target

[Service]
EnvironmentFile=${ROOT}/.env
ExecStart=/usr/local/bin/cloudflared tunnel --no-autoupdate run --token \${CF_TUNNEL_TOKEN}
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
  fi
fi

# 10. Auto-bootstrap Node lokal (velxid-daemon)
if [[ "$OPT_LOCAL_NODE" -eq 1 ]]; then
  case "$(uname -m)" in
    x86_64|amd64) DAEMON_ARCH="amd64" ;;
    aarch64|arm64) DAEMON_ARCH="arm64" ;;
    *) DAEMON_ARCH="" ;;
  esac
  if [[ -n "$DAEMON_ARCH" && -f "$ROOT/daemon-bin/velxid-daemon-linux-${DAEMON_ARCH}" ]]; then
    install -m 755 "$ROOT/daemon-bin/velxid-daemon-linux-${DAEMON_ARCH}" /usr/local/bin/velxid-daemon
    node "$ROOT/apps/web/scripts/bootstrap-local-node.mjs" || true
    if [[ "$HAS_SYSTEMD" -eq 1 ]]; then
      cat > /etc/systemd/system/velxid-daemon.service <<'VXUNIT'
[Unit]
Description=Velxid Panel Native Daemon (No Docker)
After=network-online.target velxid-gateway.service
Wants=network-online.target

[Service]
ExecStart=/usr/local/bin/velxid-daemon --config /etc/velxid/daemon.json
Restart=always
RestartSec=5
LimitNOFILE=1048576

[Install]
WantedBy=multi-user.target
VXUNIT
    fi
  fi
fi

# 11. Jalankan semua layanan panel
pkill -f "next-server" 2>/dev/null || true
pkill -f "next start" 2>/dev/null || true
if [[ "$HAS_SYSTEMD" -eq 1 ]]; then
  sed "s|/opt/velxid|$ROOT|g" "$ROOT/deploy/systemd/velxid-web.service" > /etc/systemd/system/velxid-web.service
  sed "s|/opt/velxid|$ROOT|g" "$ROOT/deploy/systemd/velxid-gateway.service" > /etc/systemd/system/velxid-gateway.service
  systemctl daemon-reload
  systemctl enable --now velxid-web velxid-gateway
  [[ "$OPT_MODE" == "tunnel" ]] && systemctl enable --now velxid-cloudflared
  [[ -f /etc/velxid/daemon.json ]] && systemctl enable --now velxid-daemon
else
  /usr/local/bin/velxid-svc restart velxid-web
  /usr/local/bin/velxid-svc restart velxid-gateway
  [[ "$OPT_MODE" == "tunnel" ]] && /usr/local/bin/velxid-svc restart velxid-cloudflared
  [[ -f /etc/velxid/daemon.json ]] && /usr/local/bin/velxid-svc restart velxid-daemon
fi

sleep 3
echo ""
ok "Velxid Panel siap digunakan (100% Native, Tanpa Docker)!"
info "Akses panel  : ${APP_URL}"
if [[ "$EXISTING_ENV" -eq 0 ]]; then
  info "Username     : ${OPT_USER}"
  info "Email admin  : ${OPT_EMAIL}"
  info "Password     : ${OPT_PASS}"
fi
info "Port terpadu : http://127.0.0.1:3000 (Web + WebSocket dalam 1 port)"
if [[ "$OPT_MODE" == "tunnel" ]]; then
  if [[ -n "$OPT_CF_API_TOKEN" ]]; then
    info "Cloudflare   : Tunnel, Public Hostname (1 app), & DNS CNAME sudah aktif otomatis!"
  else
    warn "Cloudflare   : Kamu memakai Tunnel Token biasa. Pastikan Public Hostname (${DOMAIN} -> http://127.0.0.1:3000) sudah ditambahkan di dashboard Cloudflare, atau pakai Cloudflare API Token agar full otomatis."
  fi
fi
info "Cek status   : velxid doctor"
