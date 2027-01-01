#!/usr/bin/env bash
set -euo pipefail

REPO_URL="https://github.com/Velxidcloud/velxid-panel.git"
BRANCH="main"
TMP_DIR="/tmp/velxid-installer"

[[ "$(id -u)" -eq 0 ]] || { echo "Jalankan sebagai root (gunakan sudo)."; exit 1; }

clear 2>/dev/null || true
echo "============================================"
echo "      VELXID PANEL — Native Installer"
echo "    (100% Tanpa Docker & Tanpa systemd)"
echo "============================================"
echo "  1) Install / Update Velxid Panel + Node"
echo "  2) Uninstall Panel (simpan data)"
echo "  3) Uninstall Total (hapus panel + DB)"
echo "  0) Keluar"
echo ""
read -rp "Pilih menu [1-3]: " PILIH </dev/tty

case "$PILIH" in
  1)
    echo "[velxid] Mengunduh source terbaru dari GitHub (Velxidcloud/velxid-panel)..."
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -qq && apt-get install -y -qq git curl ca-certificates
    rm -rf "$TMP_DIR"
    git clone --depth 1 -b "$BRANCH" "$REPO_URL" "$TMP_DIR"
    exec bash "$TMP_DIR/velxid-install.sh" "$@" </dev/tty
    ;;
  2)
    [[ -f /opt/velxid/velxid-install.sh ]] && exec bash /opt/velxid/velxid-install.sh --uninstall
    echo "Velxid Panel tidak ditemukan di /opt/velxid."
    ;;
  3)
    [[ -f /opt/velxid/velxid-install.sh ]] && exec bash /opt/velxid/velxid-install.sh --uninstall --purge-data
    echo "Velxid Panel tidak ditemukan di /opt/velxid."
    ;;
  0) exit 0 ;;
  *) echo "Pilihan tidak valid."; exit 1 ;;
esac
