#!/usr/bin/env bash
# velxid CLI — status, logs, update, backup, restart, doctor (Mode Native Tanpa Docker)
# Mendukung systemd maupun VPS container tanpa systemd (SysV + velxid-svc).
set -uo pipefail

VX_PANEL_DIR="${VELXID_DIR:-@@PANEL_DIR@@}"
VX_NODE_CONF="/etc/velxid/daemon.json"

HAS_SYSTEMD=0
if [[ -d /run/systemd/system ]] && command -v systemctl >/dev/null 2>&1 && systemctl list-units >/dev/null 2>&1; then
  HAS_SYSTEMD=1
fi

if [[ -t 1 ]]; then R=$'\033[31m'; G=$'\033[32m'; Y=$'\033[33m'; C=$'\033[36m'; Z=$'\033[0m'; else R=""; G=""; Y=""; C=""; Z=""; fi
say()  { printf '%s[velxid]%s %s\n' "$C" "$Z" "$*"; }
ok()   { printf '  %s[ok]%s %s\n' "$G" "$Z" "$*"; }
fail() { printf '  %s[gagal]%s %s\n' "$R" "$Z" "$*"; }
die()  { printf '%s[gagal]%s %s\n' "$R" "$Z" "$*" >&2; exit 1; }

has_panel() { [[ -f "$VX_PANEL_DIR/.env" && -f "$VX_PANEL_DIR/package.json" ]]; }
has_node()  { [[ -f "$VX_NODE_CONF" ]]; }
envget() { { grep -E "^$1=" "$VX_PANEL_DIR/.env" 2>/dev/null || true; } | head -n 1 | cut -d= -f2-; }
need_role() { has_panel || has_node || die "Tidak ada instalasi Velxid Panel di mesin ini (panel: $VX_PANEL_DIR, node: $VX_NODE_CONF)."; }

svc_unit() {
  case "${1:-}" in
    web) echo "velxid-web" ;;
    gateway) echo "velxid-gateway" ;;
    postgres|postgresql) echo "postgresql" ;;
    redis) echo "redis-server" ;;
    caddy) [[ "$HAS_SYSTEMD" -eq 1 ]] && echo "caddy" || echo "velxid-caddy" ;;
    cloudflared|tunnel) echo "velxid-cloudflared" ;;
    daemon) echo "velxid-daemon" ;;
    *) echo "$1" ;;
  esac
}

svc_active() {
  local s="$1"
  if [[ "$HAS_SYSTEMD" -eq 1 ]]; then
    systemctl is-active --quiet "$s"
  elif [[ "$s" == "postgresql" || "$s" == "redis-server" ]]; then
    service "$s" status >/dev/null 2>&1
  else
    /usr/local/bin/velxid-svc status "$s" >/dev/null 2>&1
  fi
}

svc_restart_one() {
  local s="$1"
  if [[ "$HAS_SYSTEMD" -eq 1 ]]; then
    sudo systemctl restart "$s"
  elif [[ "$s" == "postgresql" || "$s" == "redis-server" ]]; then
    sudo service "$s" restart
  else
    sudo /usr/local/bin/velxid-svc restart "$s"
  fi
}

usage() {
  cat <<USAGE
velxid — alat bantu Velxid Panel & node (mode native tanpa Docker)

  velxid status                 ringkasan layanan dan node
  velxid logs [layanan] [-f]    log (web|gateway|postgres|redis|caddy|cloudflared|daemon)
  velxid restart [layanan]      restart semua atau satu layanan
  velxid update                 bangun ulang & restart panel dari source
  velxid backup [folder]        cadangkan database PostgreSQL + .env
  velxid doctor                 periksa kesehatan; keluar kode 1 bila ada yang gagal
  velxid uninstall [--purge-data] hapus node Velxid di mesin ini (daemon & CLI)
  velxid version
USAGE
}

cmd_status() {
  need_role
  if has_panel; then
    say "Velxid Panel ($VX_PANEL_DIR)"
    for s in postgresql redis-server velxid-web velxid-gateway velxid-cloudflared; do
      if svc_active "$s"; then
        printf '  %s●%s %-20s active\n' "$G" "$Z" "$s"
      elif [[ "$s" != "velxid-cloudflared" ]]; then
        printf '  %s●%s %-20s inactive\n' "$R" "$Z" "$s"
      fi
    done
    nodes_report || true
  fi
  if has_node; then
    say "Node (velxid-daemon)"
    if svc_active velxid-daemon; then
      printf '  %s●%s velxid-daemon active\n' "$G" "$Z"
    else
      printf '  %s●%s velxid-daemon inactive\n' "$R" "$Z"
    fi
  fi
}

nodes_report() {
  local db_url rows id name on redis_pass
  db_url="$(envget DATABASE_URL)"
  redis_pass="$(envget REDIS_PASSWORD)"
  [[ -n "$db_url" ]] || return 0
  rows="$(psql "$db_url" -Atc "select id || '|' || name from \"Node\" order by name" 2>/dev/null)" || return 1
  [[ -n "$rows" ]] || { echo "  Belum ada node terdaftar."; return 0; }
  while IFS='|' read -r id name; do
    if [[ -n "$redis_pass" ]]; then
      on="$(REDISCLI_AUTH="$redis_pass" redis-cli exists "node:$id:presence" 2>/dev/null | tr -d '\r\n')"
    else
      on="$(redis-cli exists "node:$id:presence" 2>/dev/null | tr -d '\r\n')"
    fi
    if [[ "$on" == "1" ]]; then printf '  %s●%s node: %s online\n' "$G" "$Z" "$name"; else printf '  %s●%s node: %s offline\n' "$R" "$Z" "$name"; fi
  done <<<"$rows"
}

cmd_logs() {
  need_role
  local svc="" follow=()
  for a in "$@"; do case "$a" in -f|--follow) follow=(-f) ;; *) svc="$a" ;; esac; done
  if [[ "$HAS_SYSTEMD" -eq 1 ]]; then
    if [[ "$svc" == "daemon" ]] || { ! has_panel && has_node; }; then
      journalctl -u velxid-daemon -n 200 --no-pager "${follow[@]}"; return
    fi
    has_panel || die "Panel tidak ditemukan."
    if [[ -n "$svc" ]]; then
      journalctl -u "$(svc_unit "$svc")" -n 200 --no-pager "${follow[@]}"
    else
      journalctl -u velxid-web -u velxid-gateway -n 100 --no-pager "${follow[@]}"
    fi
  else
    if [[ "$svc" == "daemon" ]] || { ! has_panel && has_node; }; then
      tail -n 200 "${follow[@]}" /var/log/velxid/velxid-daemon.log; return
    fi
    has_panel || die "Panel tidak ditemukan."
    if [[ -n "$svc" ]]; then
      local u; u="$(svc_unit "$svc")"
      tail -n 200 "${follow[@]}" "/var/log/velxid/$u.log"
    else
      tail -n 100 "${follow[@]}" /var/log/velxid/velxid-web.log /var/log/velxid/velxid-gateway.log
    fi
  fi
}

cmd_restart() {
  need_role
  local svc="${1:-}"
  if [[ "$svc" == "daemon" ]] || { ! has_panel && has_node; }; then
    svc_restart_one velxid-daemon && say "velxid-daemon di-restart"; return
  fi
  if [[ -n "$svc" ]]; then
    local u; u="$(svc_unit "$svc")"
    svc_restart_one "$u" && say "$u di-restart"
  else
    svc_restart_one velxid-gateway
    svc_restart_one velxid-web
    say "velxid-web dan velxid-gateway di-restart"
  fi
}

cmd_update() {
  need_role
  has_panel || die "Perintah update hanya untuk server panel."
  say "Membangun ulang Velxid Panel di $VX_PANEL_DIR ..."
  (
    cd "$VX_PANEL_DIR"
    set -a; source .env; set +a
    npm install --include=dev
    npm run db:generate
    npx prisma db push --schema packages/db/prisma/schema.prisma --skip-generate
    npm run build -w @velxid/web
    npm run build -w @velxid/gateway
  )
  svc_restart_one velxid-gateway
  svc_restart_one velxid-web
  say "Update selesai."
}

cmd_backup() {
  has_panel || die "Backup hanya untuk server panel."
  local dir="${1:-$VX_PANEL_DIR/backups}"
  local ts; ts="$(date +%Y%m%d-%H%M%S)"
  mkdir -p "$dir"
  local db_url; db_url="$(envget DATABASE_URL)"
  say "Mencadangkan database dan .env ke $dir ..."
  pg_dump "$db_url" > "$dir/velxid-db-$ts.sql"
  cp "$VX_PANEL_DIR/.env" "$dir/velxid-env-$ts.env"
  chmod 600 "$dir/velxid-db-$ts.sql" "$dir/velxid-env-$ts.env"
  say "Cadangan selesai: $dir/velxid-db-$ts.sql"
}

cmd_doctor() {
  need_role
  local bad=0
  if has_panel; then
    say "Memeriksa Velxid Panel ($VX_PANEL_DIR) ..."
    for s in postgresql redis-server velxid-web velxid-gateway; do
      if svc_active "$s"; then ok "$s aktif"; else fail "$s tidak aktif"; bad=1; fi
    done
    local wport; wport="$(envget WEB_PORT)"; wport="${wport:-3001}"
    local gport; gport="$(envget GATEWAY_PORT)"; gport="${gport:-3000}"
    if curl -fsS "http://127.0.0.1:$wport/api/health" >/dev/null 2>&1; then ok "Web health (:$wport)"; else fail "Web health gagal (:$wport)"; bad=1; fi
    if curl -fsS "http://127.0.0.1:$gport/healthz" >/dev/null 2>&1; then ok "Gateway health (:$gport)"; else fail "Gateway health gagal (:$gport)"; bad=1; fi
    local bdir; bdir="$(envget DAEMON_BIN_DIR)"; bdir="${bdir:-$VX_PANEL_DIR/daemon-bin}"
    if [[ -f "$bdir/velxid-daemon-linux-amd64" || -f "$bdir/velxid-daemon-linux-arm64" ]]; then
      ok "Binary daemon tersedia di $bdir"
    else
      fail "Binary daemon belum dibangun di $bdir"; bad=1
    fi
  fi
  if has_node; then
    say "Memeriksa Node (velxid-daemon) ..."
    if svc_active velxid-daemon; then ok "velxid-daemon aktif"; else fail "velxid-daemon tidak aktif"; bad=1; fi
  fi
  return "$bad"
}

cmd_uninstall() {
  has_node || die "Node daemon tidak ditemukan di mesin ini."
  local purge=0
  [[ "${1:-}" == "--purge-data" ]] && purge=1
  if [[ "$HAS_SYSTEMD" -eq 1 ]]; then
    sudo systemctl disable --now velxid-daemon 2>/dev/null || true
    sudo rm -f /etc/systemd/system/velxid-daemon.service
    sudo systemctl daemon-reload 2>/dev/null || true
  else
    sudo /usr/local/bin/velxid-svc stop velxid-daemon 2>/dev/null || true
  fi
  sudo rm -f /usr/local/bin/velxid-daemon
  sudo rm -rf /etc/velxid
  if [[ "$purge" -eq 1 ]]; then
    sudo rm -rf /var/lib/velxid
    say "Data server di /var/lib/velxid ikut dihapus."
  fi
  if ! has_panel; then
    sudo rm -f /usr/local/bin/velxid
  fi
  say "Node Velxid berhasil dihapus."
}

cmd_version() {
  if command -v velxid-daemon >/dev/null 2>&1; then
    velxid-daemon --version
  else
    echo "Velxid Panel CLI (native, tanpa Docker)"
  fi
}

sub="${1:-help}"; shift || true
case "$sub" in
  status) cmd_status "$@" ;;
  logs) cmd_logs "$@" ;;
  restart) cmd_restart "$@" ;;
  update) cmd_update "$@" ;;
  backup) cmd_backup "$@" ;;
  doctor) cmd_doctor "$@" ;;
  uninstall) cmd_uninstall "$@" ;;
  version|-v|--version) cmd_version ;;
  *) usage ;;
esac
