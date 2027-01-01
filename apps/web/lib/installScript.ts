import { createHash } from "node:crypto";
import { readFile } from "node:fs/promises";
import path from "node:path";
import { env } from "./env";

export type Arch = "amd64" | "arm64";

const cache = new Map<Arch, { sha: string; buf: Buffer }>();

export async function daemonBinary(arch: Arch): Promise<{ sha: string; buf: Buffer } | null> {
  const hit = cache.get(arch);
  if (hit) return hit;
  try {
    const buf = await readFile(path.join(env().DAEMON_BIN_DIR, `velxid-daemon-linux-${arch}`));
    if (buf.length < 100_000) return null;
    const v = { sha: createHash("sha256").update(buf).digest("hex"), buf };
    cache.set(arch, v);
    return v;
  } catch {
    return null;
  }
}

// CATATAN: jangan memakai backtick atau tanda dolar-kurung-kurawal di dalam skrip bash ini.
const TEMPLATE = String.raw`#!/usr/bin/env bash
# Velxid Panel: pemasang node native tanpa Docker (mendukung systemd & non-systemd)
set -euo pipefail
PANEL_URL='@@PANEL@@'
SHA_AMD64='@@SHA_AMD64@@'
SHA_ARM64='@@SHA_ARM64@@'

say() { printf '\033[36m[velxid-node]\033[0m %s\n' "$*"; }
die() { printf '\033[31m[gagal]\033[0m %s\n' "$*" >&2; exit 1; }

[ "$(id -u)" -eq 0 ] || die "Jalankan sebagai root (gunakan sudo)."
command -v curl >/dev/null 2>&1 || die "curl belum terpasang (apt install curl)."

case "$(uname -m)" in
  x86_64|amd64) ARCH=amd64; WANT="$SHA_AMD64" ;;
  aarch64|arm64) ARCH=arm64; WANT="$SHA_ARM64" ;;
  *) die "Arsitektur $(uname -m) tidak didukung." ;;
esac
[ -n "$WANT" ] || die "Binary daemon untuk $ARCH tidak tersedia di panel (cek: velxid doctor di server panel)."

say "Memeriksa runtime native (curl, git, jq, tar, unzip) ..."
if command -v apt-get >/dev/null 2>&1; then
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -qq >/dev/null 2>&1 || true
  apt-get install -y -qq curl git jq tar unzip ca-certificates >/dev/null 2>&1 || true
fi

TMP="$(mktemp)"
trap 'rm -f "$TMP"' EXIT
say "Mengunduh velxid-daemon ($ARCH) ..."
curl -fsSL "$PANEL_URL/api/install/daemon?arch=$ARCH" -o "$TMP"
GOT="$(sha256sum "$TMP" | cut -d' ' -f1)"
[ "$GOT" = "$WANT" ] || die "Checksum daemon tidak cocok. Pemasangan dibatalkan."
install -m 755 "$TMP" /usr/local/bin/velxid-daemon

mkdir -p /etc/velxid /var/lib/velxid /var/log/velxid /run/velxid
umask 077
cat > /etc/velxid/daemon.json <<'VXCONF'
@@CONFIG@@
VXCONF
chmod 600 /etc/velxid/daemon.json
umask 022

if [ ! -f /opt/velxid/.env ] && curl -fsSL "$PANEL_URL/velxid-cli.sh" -o /usr/local/bin/velxid.new; then
  sed -i 's|@@PANEL_DIR@@|/opt/velxid|g' /usr/local/bin/velxid.new
  install -m 755 /usr/local/bin/velxid.new /usr/local/bin/velxid
  rm -f /usr/local/bin/velxid.new
fi

if [ -d /run/systemd/system ] && command -v systemctl >/dev/null 2>&1 && systemctl list-units >/dev/null 2>&1; then
  cat > /etc/systemd/system/velxid-daemon.service <<'VXUNIT'
[Unit]
Description=Velxid Panel Native Daemon (No Docker)
After=network-online.target
Wants=network-online.target

[Service]
ExecStart=/usr/local/bin/velxid-daemon --config /etc/velxid/daemon.json
Restart=always
RestartSec=5
LimitNOFILE=1048576

[Install]
WantedBy=multi-user.target
VXUNIT
  systemctl daemon-reload
  systemctl enable velxid-daemon >/dev/null 2>&1
  systemctl restart velxid-daemon
  sleep 3
  if systemctl is-active --quiet velxid-daemon; then
    say "Velxid Daemon (systemd, tanpa Docker) berjalan."
  else
    die "Daemon gagal start. Lihat: journalctl -u velxid-daemon -n 50"
  fi
else
  say "VPS tanpa systemd terdeteksi — menjalankan velxid-daemon di latar belakang ..."
  if [ -x /usr/local/bin/velxid-svc ]; then
    /usr/local/bin/velxid-svc restart velxid-daemon
  else
    pkill -f '/usr/local/bin/velxid-daemon' 2>/dev/null || true
    nohup /usr/local/bin/velxid-daemon --config /etc/velxid/daemon.json >> /var/log/velxid/velxid-daemon.log 2>&1 &
    echo $! > /run/velxid/velxid-daemon.pid
  fi
  sleep 2
  say "Velxid Daemon (mode background tanpa Docker) berjalan. Log: /var/log/velxid/velxid-daemon.log"
fi
`;

export function buildNodeInstallScript(token: string, shas: { amd64: string; arm64: string }): string {
  const config = JSON.stringify({ panelUrl: env().origin, token, dataDir: "/var/lib/velxid" }, null, 2);
  return TEMPLATE.replace("@@PANEL@@", env().origin)
    .replace("@@SHA_AMD64@@", shas.amd64)
    .replace("@@SHA_ARM64@@", shas.arm64)
    .replace("@@CONFIG@@", () => config);
}
