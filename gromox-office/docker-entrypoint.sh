#!/bin/bash
set -e

# Source environment variables
if [ -f /home/vars/var.env ]; then
  set -a
  . /home/vars/var.env
  set +a
fi

# Apply timezone from var.env (TIMEZONE); falls back to the image default if unset/invalid
if [ -n "${TIMEZONE}" ] && [ -f "/usr/share/zoneinfo/${TIMEZONE}" ]; then
  ln -sf "/usr/share/zoneinfo/${TIMEZONE}" /etc/localtime
  echo "${TIMEZONE}" > /etc/timezone
fi

# Markers live on the shared /data volume, alongside the databases they guard.
MARKER_DIR="/data/.setup-office"
mkdir -p "${MARKER_DIR}"

# Allow forced reconfiguration via environment variable. This drops and
# recreates the databases, so it destroys their contents.
if [ "${FORCE_RECONFIG}" = "true" ]; then
  rm -f "${MARKER_DIR}"/*_done
fi

# Run the configuration step on EVERY start. It writes into image-layer paths
# that no volume covers, so a rebuild resets them while the volumes survive;
# gating this on a volume-backed marker left the services pointing at config
# files that no longer existed. entrypoint.sh is idempotent now -- the
# destructive database steps inside it carry their own markers.
/home/entrypoint.sh

# ── SSL certificate config ────────────────────────────────────────
# Create nginx SSL config pointing to shared cert volume
mkdir -p /etc/grommunio-common/nginx
cat > /etc/grommunio-common/nginx/ssl_certificate.conf <<'SSLEOF'
ssl_certificate /etc/grommunio-common/ssl/server-bundle.pem;
ssl_certificate_key /etc/grommunio-common/ssl/server.key;
SSLEOF

# ── Port remapping ─────────────────────────────────────────────────
# Remap nginx: 80 -> 8080, 443 -> 8443
for f in /usr/share/grommunio-common/nginx.conf /etc/nginx/nginx.conf; do
  [ -f "$f" ] || continue
  sed -i 's/\blisten\s\+80\b/listen 8080/g; s/\blisten\s\+\[::]\:80\b/listen [::]:8080/g' "$f"
  sed -i 's/\blisten\s\+443\b/listen 8443/g; s/\blisten\s\+\[::]\:443\b/listen [::]:8443/g' "$f"
done

# ── Conditional services ──────────────────────────────────────────

# Enable files cron for background tasks
if [ "$ENABLE_FILES" = "true" ]; then
  echo "*/5 * * * * grofiles /usr/bin/php -f /usr/share/grommunio-files/cron.php" > /etc/cron.d/grommunio-files
fi

# ── Runtime directories ───────────────────────────────────────────
# /run is a fresh tmpfs on every container start, so the per-service socket
# directories (/run/php-fpm, /run/gromox, ...) are gone. On a systemd host
# these are recreated by systemd-tmpfiles; without them php-fpm and friends
# fail to bind their sockets. The packages ship the correct owner/mode
# declarations under /usr/lib/tmpfiles.d, so just replay them here.
systemd-tmpfiles --create 2>/dev/null || true

exec /usr/local/bin/supervisord -n -c /etc/supervisord.conf
