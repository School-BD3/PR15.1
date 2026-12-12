#!/usr/bin/env bash
set -euo pipefail

if [ $# -lt 1 ]; then
  echo "Usage: $0 <path_to_backup_archive.tar.gz>"
  exit 1
fi

ARCHIVE_PATH="$1"
if [ ! -f "$ARCHIVE_PATH" ]; then
  echo "[ERROR] Backup file not found: $ARCHIVE_PATH"
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
PROJECT_NAME="$(basename "$PROJECT_DIR" | tr '[:upper:]' '[:lower:]' | sed 's/[^a-z0-9_-]//g')"
TEMP_DIR="$(mktemp -d)"

trap 'rm -rf "$TEMP_DIR"' EXIT

echo "[INFO] Extracting backup archive ${ARCHIVE_PATH}..."
tar -xzf "$ARCHIVE_PATH" -C "$TEMP_DIR"

echo "[INFO] Stopping running services before restore..."
cd "$PROJECT_DIR"
docker compose stop openhab influxdb grafana

restore_volume() {
  local vol_name="$1"
  local archive_file="$2"
  if [ -f "${TEMP_DIR}/${archive_file}" ]; then
    echo "[INFO] Restoring volume ${vol_name} from ${archive_file}..."
    docker volume create "$vol_name" >/dev/null
    docker run --rm       -v "${vol_name}:/target"       -v "${TEMP_DIR}:/backup:ro"       alpine sh -c "rm -rf /target/* /target/..?* /target/.[!.]* 2>/dev/null || true; tar -xzf /backup/${archive_file} -C /target"
  else
    echo "[WARN] Archive ${archive_file} not found inside backup, skipping."
  fi
}

restore_volume "${PROJECT_NAME}_openhab_conf" "openhab_conf.tar.gz"
restore_volume "${PROJECT_NAME}_openhab_userdata" "openhab_userdata.tar.gz"
restore_volume "${PROJECT_NAME}_openhab_addons" "openhab_addons.tar.gz"
restore_volume "${PROJECT_NAME}_influxdb_data" "influxdb_data.tar.gz"
restore_volume "${PROJECT_NAME}_grafana_data" "grafana_data.tar.gz"

echo "[INFO] Starting services back up..."
docker compose up -d
echo "[DONE] Restore completed successfully."
