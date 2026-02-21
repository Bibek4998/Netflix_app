#!/bin/bash
# ─────────────────────────────────────────────────────────────────────────────
# backup.sh – Netflix Clone Daily Backup Script
# Scheduled via cron at 22:00 (10pm) every day
#
# Since this is a frontend-only app (no backend/DB of our own),
# this script backs up:
#   1. Application static files / build artifacts
#   2. Docker volumes (if any)
#   3. Kubernetes configuration state (namespaces, deployments, secrets)
#   4. (Optional) External database – uncomment and configure if you add one
# ─────────────────────────────────────────────────────────────────────────────

set -euo pipefail

# ── Configuration ─────────────────────────────────────────────────────────────
BACKUP_BASE_DIR="/var/backups/netflix-clone"
DATE=$(date +"%Y-%m-%d_%H-%M-%S")
BACKUP_DIR="${BACKUP_BASE_DIR}/${DATE}"
LOG_FILE="/var/log/netflix-backup.log"
RETENTION_DAYS=30                  # Keep backups for 30 days
K8S_NAMESPACES=("production" "staging" "monitoring")

# ── Optional: S3 upload (uncomment and set bucket)
# S3_BUCKET="s3://your-backup-bucket/netflix-clone"
# AWS_REGION="us-east-1"

# ── Logging helper ────────────────────────────────────────────────────────────
log() {
  echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" | tee -a "$LOG_FILE"
}

# ── Ensure backup directory exists ────────────────────────────────────────────
mkdir -p "$BACKUP_DIR"
log "=== Starting Netflix Clone Backup: ${DATE} ==="

# ── 1. Application Build Artifact Backup ─────────────────────────────────────
log "--- [1/4] Backing up application artifacts ---"
APP_BACKUP="${BACKUP_DIR}/app-artifacts"
mkdir -p "$APP_BACKUP"

# Backup the deployed nginx html (the built React app)
if [ -d "/usr/share/nginx/html" ]; then
  cp -r /usr/share/nginx/html "${APP_BACKUP}/nginx-html"
  log "    Nginx html backed up"
fi

# Backup nginx config
if [ -d "/etc/nginx" ]; then
  cp -r /etc/nginx "${APP_BACKUP}/nginx-config"
  log "    Nginx config backed up"
fi

# Backup Dockerfile and compose files from repo
if [ -d "/home/vagrant/netflix-clone" ]; then
  tar -czf "${APP_BACKUP}/source-config.tar.gz" \
    -C /home/vagrant/netflix-clone \
    Dockerfile docker-compose.yml nginx.conf Jenkinsfile 2>/dev/null || true
  log "    Source config files backed up"
fi

# ── 2. Docker Volumes Backup ──────────────────────────────────────────────────
log "--- [2/4] Backing up Docker volumes ---"
DOCKER_BACKUP="${BACKUP_DIR}/docker-volumes"
mkdir -p "$DOCKER_BACKUP"

if command -v docker &>/dev/null; then
  VOLUMES=$(docker volume ls -q 2>/dev/null || echo "")
  for vol in $VOLUMES; do
    log "    Backing up volume: $vol"
    docker run --rm \
      -v "${vol}:/data:ro" \
      -v "${DOCKER_BACKUP}:/backup" \
      alpine tar -czf "/backup/${vol}.tar.gz" -C /data . 2>/dev/null || \
      log "    WARNING: Could not backup volume $vol"
  done
else
  log "    Docker not available – skipping volume backup"
fi

# ── 3. Kubernetes State Backup ───────────────────────────────────────────────
log "--- [3/4] Backing up Kubernetes cluster state ---"
K8S_BACKUP="${BACKUP_DIR}/kubernetes"
mkdir -p "$K8S_BACKUP"

if command -v kubectl &>/dev/null && kubectl get nodes &>/dev/null 2>&1; then
  for ns in "${K8S_NAMESPACES[@]}"; do
    log "    Backing up namespace: $ns"
    mkdir -p "${K8S_BACKUP}/${ns}"

    for resource in deployments services configmaps ingresses hpa; do
      kubectl get "$resource" -n "$ns" -o yaml \
        > "${K8S_BACKUP}/${ns}/${resource}.yaml" 2>/dev/null || true
    done

    # Export secrets (values are base64 encoded — handle with care)
    kubectl get secrets -n "$ns" -o yaml \
      > "${K8S_BACKUP}/${ns}/secrets.yaml" 2>/dev/null || true
  done

  # Cluster-level resources
  kubectl get nodes -o yaml > "${K8S_BACKUP}/nodes.yaml" 2>/dev/null || true
  kubectl get pv -o yaml    > "${K8S_BACKUP}/persistent-volumes.yaml" 2>/dev/null || true

  log "    Kubernetes state backup complete"
else
  log "    kubectl not available or cluster unreachable – skipping K8s backup"
fi

# ── 4. Optional: External Database Backup ────────────────────────────────────
# Uncomment and configure if you add a database (PostgreSQL example):
#
# log "--- [4/4] Database backup ---"
# DB_BACKUP="${BACKUP_DIR}/database"
# mkdir -p "$DB_BACKUP"
#
# export PGPASSWORD="${DB_PASSWORD}"
# pg_dump -h "${DB_HOST}" -U "${DB_USER}" -d "${DB_NAME}" \
#   | gzip > "${DB_BACKUP}/${DB_NAME}_${DATE}.sql.gz"
# log "    Database dump: ${DB_NAME}_${DATE}.sql.gz"
#
# # Full DB migration task (run only when MIGRATE=true)
# if [ "${MIGRATE:-false}" = "true" ]; then
#   log "    Running database migration..."
#   psql -h "${DB_HOST}" -U "${DB_USER}" -d "${DB_NAME}" \
#     -f /opt/netflix-clone/migrations/latest.sql
#   log "    Migration complete"
# fi

log "--- [4/4] No external database configured (frontend-only app) ---"

# ── Compress the full backup ──────────────────────────────────────────────────
log "--- Compressing backup ---"
ARCHIVE="${BACKUP_BASE_DIR}/netflix-backup-${DATE}.tar.gz"
tar -czf "$ARCHIVE" -C "$BACKUP_BASE_DIR" "$DATE"
rm -rf "$BACKUP_DIR"    # Remove uncompressed dir
log "    Archive: $ARCHIVE ($(du -sh "$ARCHIVE" | cut -f1))"

# ── Optional: Upload to S3 ────────────────────────────────────────────────────
# if command -v aws &>/dev/null; then
#   aws s3 cp "$ARCHIVE" "${S3_BUCKET}/$(basename $ARCHIVE)" --region "$AWS_REGION"
#   log "    Uploaded to S3: ${S3_BUCKET}/$(basename $ARCHIVE)"
# fi

# ── Retention: Delete backups older than RETENTION_DAYS ──────────────────────
log "--- Applying retention policy (keep ${RETENTION_DAYS} days) ---"
find "$BACKUP_BASE_DIR" -name "netflix-backup-*.tar.gz" \
  -mtime "+${RETENTION_DAYS}" -delete -print | while read -r f; do
  log "    Deleted old backup: $f"
done

# ── Summary ───────────────────────────────────────────────────────────────────
log "=== Backup complete: ${ARCHIVE} ==="
log "=== Total backups stored: $(ls "${BACKUP_BASE_DIR}"/*.tar.gz 2>/dev/null | wc -l) ==="
