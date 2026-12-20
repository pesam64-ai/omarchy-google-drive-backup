#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN_DIR="${HOME}/.local/bin"
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/omarchy-gdrive-backup"
SYSTEMD_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
PLUGIN_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/omarchy/plugins/local.gdrive-backup"

mkdir -p "${BIN_DIR}" "${CONFIG_DIR}" "${SYSTEMD_DIR}" "${PLUGIN_DIR}"

install -m 755 "${REPO_DIR}/bin/omarchy-gdrive-backup" "${BIN_DIR}/omarchy-gdrive-backup"
echo "Installed CLI -> ${BIN_DIR}/omarchy-gdrive-backup"

if [[ ! -f "${CONFIG_DIR}/config.env" ]]; then
  install -m 644 "${REPO_DIR}/config/config.env.example" "${CONFIG_DIR}/config.env"
  echo "Created config -> ${CONFIG_DIR}/config.env"
else
  echo "Keeping existing config -> ${CONFIG_DIR}/config.env"
fi

if [[ ! -f "${CONFIG_DIR}/excludes.txt" ]]; then
  install -m 644 "${REPO_DIR}/config/excludes.txt" "${CONFIG_DIR}/excludes.txt"
  echo "Created excludes -> ${CONFIG_DIR}/excludes.txt"
else
  echo "Keeping existing excludes -> ${CONFIG_DIR}/excludes.txt"
fi

install -m 644 "${REPO_DIR}/systemd/"*.service "${SYSTEMD_DIR}/"
install -m 644 "${REPO_DIR}/systemd/"*.timer "${SYSTEMD_DIR}/"
echo "Installed systemd user units -> ${SYSTEMD_DIR}/"

install -m 644 "${REPO_DIR}/plugin/manifest.json" "${PLUGIN_DIR}/manifest.json"
install -m 644 "${REPO_DIR}/plugin/BarWidget.qml" "${PLUGIN_DIR}/BarWidget.qml"
echo "Installed Omarchy bar plugin -> ${PLUGIN_DIR}/"

echo
echo "Done! Next steps:"
echo "  1. Run setup:         omarchy-gdrive-backup setup"
echo "  2. Enable timers:     systemctl --user daemon-reload && systemctl --user enable --now omarchy-gdrive-backup.timer omarchy-gdrive-prune.timer"
echo "  3. Enable bar widget: omarchy plugin enable local.gdrive-backup"
