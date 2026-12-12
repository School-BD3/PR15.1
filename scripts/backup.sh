#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
BACKUP_ROOT="${PROJECT_DIR}/backups"
TIMESTAMP="$(date +"%Y%m%d_%H%M%S")"
BACKUP_DIR="${BACKUP_ROOT}/backup_${TIMESTAMP}"

# Load .env if present
if [ -f "${PROJECT_DIR}/.env" ]; then
  set -a
  source "${PROJECT_DIR}/.env"
  set +a
fi

RETENTION_DAYS="${BACKUP_RETENTION_DAYS:-7}"

# Determine Docker Compose project prefix dynamically
PROJECT_NAME="$(basename "$PROJECT_DIR" | tr '[:upper:]' '[:lower:]' | sed 's/[^a-z0-9_-]//g')"

mkdir -p "$BACKUP_DIR"
echo "[INFO] Starting backup at ${TIMESTAMP} into ${BACKUP_DIR}..."

backup_volume() {
  local vol_name="$1"
  local archive_name="$2"
  if docker volume inspect "$vol_name" >/dev/null 2>&1; then
    echo "[INFO] Backing up volume: ${vol_name} -> ${archive_name}"
    docker run --rm       -v "${vol_name}:/source:ro"       -v "${BACKUP_DIR}:/backup"       alpine tar -czf "/backup/${archive_name}" -C /source .
  else
    echo "[WARN] Volume ${vol_name} not found, skipping."
  fi
}

# 1. OpenHAB configuration & userdata volumes
backup_volume "${PROJECT_NAME}_openhab_conf" "openhab_conf.tar.gz"
backup_volume "${PROJECT_NAME}_openhab_userdata" "openhab_userdata.tar.gz"
backup_volume "${PROJECT_NAME}_openhab_addons" "openhab_addons.tar.gz"

# 2. InfluxDB logical backup (if container is running) + volume backup
if docker ps --format '{{.Names}}' | grep -q '^influxdb$'; then
  echo "[INFO] Creating InfluxDB logical backup..."
  docker exec influxdb influx backup /tmp/influx_dump     --org "${INFLUXDB_ORG:-smart_home}"     --token "${INFLUXDB_ADMIN_TOKEN:-my-super-secret-auth-token-2026}" >/dev/null 2>&1 || true
  docker cp influxdb:/tmp/influx_dump "${BACKUP_DIR}/influxdb_dump" 2>/dev/null || true
  docker exec influxdb rm -rf /tmp/influx_dump >/dev/null 2>&1 || true
fi
backup_volume "${PROJECT_NAME}_influxdb_data" "influxdb_data.tar.gz"

# 3. Grafana dashboards & settings volume
backup_volume "${PROJECT_NAME}_grafana_data" "grafana_data.tar.gz"

# 4. Pack everything into a single archive
FINAL_ARCHIVE="${BACKUP_ROOT}/openhab_stack_${TIMESTAMP}.tar.gz"
tar -czf "$FINAL_ARCHIVE" -C "$BACKUP_DIR" .
rm -rf "$BACKUP_DIR"

echo "[INFO] Backup completed: ${FINAL_ARCHIVE}"

# 5. Rotation policy: delete archives older than RETENTION_DAYS
echo "[INFO] Applying retention policy: removing backups older than ${RETENTION_DAYS} days..."
find "$BACKUP_ROOT" -name "openhab_stack_*.tar.gz" -type f -mtime +"$RETENTION_DAYS" -delete
echo "[DONE] Backup & rotation finished successfully."
