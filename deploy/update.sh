#!/bin/bash
# Deploys the latest master. Installed as /usr/local/bin/cwsite-update;
# run it with sudo.
set -euo pipefail

APP_DIR="/srv/cwsite"
APP_USER="cwsite"

sudo -u "$APP_USER" -H bash -c "cd '$APP_DIR' && git pull --ff-only && npm ci --omit=dev"
install -m 0644 "$APP_DIR/deploy/cwsite.service" /etc/systemd/system/cwsite.service
install -m 0644 "$APP_DIR/deploy/Caddyfile" /etc/caddy/Caddyfile
systemctl daemon-reload
systemctl restart cwsite
caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile
systemctl reload caddy
