#!/bin/bash
# healthcheck.sh – Checks app is up; alerts via email if down

APP_URL="http://localhost/health"
ALERT_EMAIL="devops@example.com"

if ! curl -sf "$APP_URL" > /dev/null; then
  echo "[$(date)] ALERT: Netflix Clone health check FAILED at ${APP_URL}" | \
    mail -s "⚠️ Netflix Clone DOWN" "$ALERT_EMAIL" 2>/dev/null || true
  echo "[$(date)] Health check FAILED"
else
  echo "[$(date)] Health check OK"
fi
