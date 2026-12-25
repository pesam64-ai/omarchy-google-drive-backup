#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN_DIR="${HOME}/.local/bin"
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/omarchy-gdrive-backup"
SYSTEMD_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
PLUGIN_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/omarchy/plugins/local.gdrive-backup"
INSTALL_MANIFEST="${CONFIG_DIR}/.install-manifest"

# Refuse symlinked target directories
for dir in "${BIN_DIR}" "${CONFIG_DIR}" "${SYSTEMD_DIR}" "${PLUGIN_DIR}"; do
  if [[ -L "${dir}" ]]; then
    echo "ERROR: Refusing to install into symlinked directory: ${dir}" >&2
    exit 1
  fi
done

in_manifest() {
  local target="$1"
  [[ -f "${INSTALL_MANIFEST}" && ! -L "${INSTALL_MANIFEST}" ]] && grep -Fxq "${target}" "${INSTALL_MANIFEST}"
}

belongs_to_install() {
  local target="$1"
  local kind="$2"

  if [[ -L "${target}" ]]; then
    return 1
  fi
  if [[ -d "${target}" ]]; then
    return 1
  fi
  if [[ ! -e "${target}" ]]; then
    return 0
  fi
  if in_manifest "${target}"; then
    return 0
  fi

  case "${kind}" in
    cli)
      grep -Fq 'APP_NAME="omarchy-gdrive-backup"' "${target}" 2>/dev/null
      ;;
    systemd)
      grep -Fxq '# Managed-By: omarchy-google-drive-backup' "${target}" 2>/dev/null
      ;;
    manifest)
      python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); sys.exit(0 if d.get("id")=="local.gdrive-backup" else 1)' "${target}" 2>/dev/null
      ;;
    qml)
      grep -Fq 'moduleName: "gdrive-backup"' "${target}" 2>/dev/null
      ;;
    restore_qml|restore_js)
      grep -Fxq '// Managed-By: omarchy-google-drive-backup' "${target}" 2>/dev/null
      ;;
    *)
      return 1
      ;;
  esac
}

# Check all targets for conflicts BEFORE creating or modifying any file
CLI_TARGET="${BIN_DIR}/omarchy-gdrive-backup"
PLUGIN_MANIFEST_TARGET="${PLUGIN_DIR}/manifest.json"
PLUGIN_QML_TARGET="${PLUGIN_DIR}/BarWidget.qml"
PLUGIN_RESTORE_QML_TARGET="${PLUGIN_DIR}/RestoreView.qml"
PLUGIN_RESTORE_JS_TARGET="${PLUGIN_DIR}/RestoreModel.js"

declare -a CONFLICTS=()
declare -a SYSTEMD_SOURCES=()
declare -a SYSTEMD_TARGETS=()

if [[ -e "${CLI_TARGET}" || -L "${CLI_TARGET}" ]]; then
  if ! belongs_to_install "${CLI_TARGET}" "cli"; then
    CONFLICTS+=("${CLI_TARGET}")
  fi
fi

for src in "${REPO_DIR}/systemd/"*.service "${REPO_DIR}/systemd/"*.timer; do
  base="$(basename "${src}")"
  dst="${SYSTEMD_DIR}/${base}"
  SYSTEMD_SOURCES+=("${src}")
  SYSTEMD_TARGETS+=("${dst}")
  if [[ -e "${dst}" || -L "${dst}" ]]; then
    if ! belongs_to_install "${dst}" "systemd"; then
      CONFLICTS+=("${dst}")
    fi
  fi
done

if [[ -e "${PLUGIN_MANIFEST_TARGET}" || -L "${PLUGIN_MANIFEST_TARGET}" ]]; then
  if ! belongs_to_install "${PLUGIN_MANIFEST_TARGET}" "manifest"; then
    CONFLICTS+=("${PLUGIN_MANIFEST_TARGET}")
  fi
fi

if [[ -e "${PLUGIN_QML_TARGET}" || -L "${PLUGIN_QML_TARGET}" ]]; then
  if ! belongs_to_install "${PLUGIN_QML_TARGET}" "qml"; then
    CONFLICTS+=("${PLUGIN_QML_TARGET}")
  fi
fi

if [[ -e "${PLUGIN_RESTORE_QML_TARGET}" || -L "${PLUGIN_RESTORE_QML_TARGET}" ]]; then
  if ! belongs_to_install "${PLUGIN_RESTORE_QML_TARGET}" "restore_qml"; then
    CONFLICTS+=("${PLUGIN_RESTORE_QML_TARGET}")
  fi
fi

if [[ -e "${PLUGIN_RESTORE_JS_TARGET}" || -L "${PLUGIN_RESTORE_JS_TARGET}" ]]; then
  if ! belongs_to_install "${PLUGIN_RESTORE_JS_TARGET}" "restore_js"; then
    CONFLICTS+=("${PLUGIN_RESTORE_JS_TARGET}")
  fi
fi

if [[ -L "${INSTALL_MANIFEST}" ]]; then
  CONFLICTS+=("${INSTALL_MANIFEST}")
fi

if (( ${#CONFLICTS[@]} > 0 )); then
  echo "ERROR: Refusing to overwrite existing files not owned by omarchy-gdrive-backup:" >&2
  for path in "${CONFLICTS[@]}"; do
    echo "  - ${path}" >&2
  done
  echo "Move or remove the conflicting file(s) and re-run ./install.sh." >&2
  exit 1
fi

mkdir -p "${BIN_DIR}" "${SYSTEMD_DIR}" "${PLUGIN_DIR}"
mkdir -p -m 700 "${CONFIG_DIR}"
chmod 700 "${CONFIG_DIR}" 2>/dev/null || true

install -m 755 "${REPO_DIR}/bin/omarchy-gdrive-backup" "${CLI_TARGET}"
echo "Installed CLI -> ${CLI_TARGET}"

if [[ ! -e "${CONFIG_DIR}/config.env" && ! -L "${CONFIG_DIR}/config.env" ]]; then
  install -m 600 "${REPO_DIR}/config/config.env.example" "${CONFIG_DIR}/config.env"
  echo "Created config -> ${CONFIG_DIR}/config.env"
else
  echo "Keeping existing config -> ${CONFIG_DIR}/config.env"
fi

if [[ ! -e "${CONFIG_DIR}/excludes.txt" && ! -L "${CONFIG_DIR}/excludes.txt" ]]; then
  install -m 600 "${REPO_DIR}/config/excludes.txt" "${CONFIG_DIR}/excludes.txt"
  echo "Created excludes -> ${CONFIG_DIR}/excludes.txt"
else
  echo "Keeping existing excludes -> ${CONFIG_DIR}/excludes.txt"
fi

for i in "${!SYSTEMD_SOURCES[@]}"; do
  install -m 644 "${SYSTEMD_SOURCES[$i]}" "${SYSTEMD_TARGETS[$i]}"
done
echo "Installed systemd user units -> ${SYSTEMD_DIR}/"

install -m 644 "${REPO_DIR}/manifest.json" "${PLUGIN_MANIFEST_TARGET}"
install -m 644 "${REPO_DIR}/BarWidget.qml" "${PLUGIN_QML_TARGET}"
install -m 644 "${REPO_DIR}/RestoreView.qml" "${PLUGIN_RESTORE_QML_TARGET}"
install -m 644 "${REPO_DIR}/RestoreModel.js" "${PLUGIN_RESTORE_JS_TARGET}"
echo "Installed Omarchy bar plugin -> ${PLUGIN_DIR}/"

# Record owned targets atomically for future upgrades
python3 - "${INSTALL_MANIFEST}" "${CLI_TARGET}" "${PLUGIN_MANIFEST_TARGET}" "${PLUGIN_QML_TARGET}" "${PLUGIN_RESTORE_QML_TARGET}" "${PLUGIN_RESTORE_JS_TARGET}" "${SYSTEMD_TARGETS[@]}" <<'PY'
import os, sys, tempfile
manifest = sys.argv[1]
entries = sys.argv[2:]
manifest_dir = os.path.dirname(os.path.abspath(manifest))
fd, tmp = tempfile.mkstemp(prefix=".install-manifest.", suffix=".tmp", dir=manifest_dir)
try:
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        f.write("\n".join(entries) + "\n")
        f.flush()
        os.fsync(f.fileno())
    os.chmod(tmp, 0o600)
    os.replace(tmp, manifest)
except Exception:
    try:
        os.unlink(tmp)
    except OSError:
        pass
    raise
PY

echo
echo "Done! Next steps:"
echo "  1. Run setup:         omarchy-gdrive-backup setup"
echo "  2. Enable timers:     systemctl --user daemon-reload && systemctl --user enable --now omarchy-gdrive-backup.timer omarchy-gdrive-prune.timer"
echo "  3. Enable bar widget: omarchy plugin enable local.gdrive-backup"
echo "  4. Reload shell:      omarchy-restart-shell"
