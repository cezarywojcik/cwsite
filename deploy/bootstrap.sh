#!/bin/bash
# Bootstraps a fresh Ubuntu 26.04 droplet for cezarywojcik.com.
# Paste this whole file as the droplet's user data (see deploy/README.md).
# Output lands in /var/log/cloud-init-output.log.
set -euo pipefail

# ---- [ edit before pasting ] -----------------------------------------------

AUTHOR_EMAIL="test@example.com"   # contact form messages go here
SITE_URL="https://cezarywojcik.com"

# ---- [ defaults ] ----------------------------------------------------------

DEPLOY_USER="deploy"              # SSH login with sudo
APP_USER="cwsite"                 # runs the Node app, owns the checkout
APP_DIR="/srv/cwsite"
APP_PORT=3000
REPO_URL="https://github.com/cezarywojcik/cwsite.git"
REPO_BRANCH="master"

export DEBIAN_FRONTEND=noninteractive

# ---- [ packages ] ----------------------------------------------------------

apt-get update
apt-get -y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold upgrade
apt-get install -y ca-certificates curl gnupg git ufw unattended-upgrades \
  debian-keyring debian-archive-keyring apt-transport-https

install -d -m 0755 /etc/apt/keyrings

curl -fsSL https://dl.cloudsmith.io/public/caddy/stable/gpg.key \
  | gpg --dearmor -o /etc/apt/keyrings/caddy-stable.gpg
echo "deb [signed-by=/etc/apt/keyrings/caddy-stable.gpg] https://dl.cloudsmith.io/public/caddy/stable/deb/debian any-version main" \
  > /etc/apt/sources.list.d/caddy-stable.list

curl -fsSL https://deb.nodesource.com/gpgkey/nodesource-repo.gpg.key \
  | gpg --dearmor -o /etc/apt/keyrings/nodesource.gpg
echo "deb [signed-by=/etc/apt/keyrings/nodesource.gpg] https://deb.nodesource.com/node_24.x nodistro main" \
  > /etc/apt/sources.list.d/nodesource.list

apt-get update
apt-get install -y caddy nodejs

# Send-only MTA for the contact form's sendmail transport; never listens
# on a public interface.
debconf-set-selections <<'EOF'
postfix postfix/main_mailer_type select Internet Site
postfix postfix/mailname string cezarywojcik.com
EOF
apt-get install -y postfix
postconf -e "inet_interfaces = loopback-only" "mydestination = localhost"
systemctl restart postfix

# ---- [ automatic security updates ] ----------------------------------------

cat > /etc/apt/apt.conf.d/20auto-upgrades <<'EOF'
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
EOF
systemctl enable --now unattended-upgrades

# ---- [ users ] -------------------------------------------------------------

if ! id "$DEPLOY_USER" >/dev/null 2>&1; then
  adduser --disabled-password --gecos "" "$DEPLOY_USER"
fi
usermod -aG sudo "$DEPLOY_USER"
echo "$DEPLOY_USER ALL=(ALL) NOPASSWD:ALL" > "/etc/sudoers.d/90-$DEPLOY_USER"
chmod 0440 "/etc/sudoers.d/90-$DEPLOY_USER"

# DigitalOcean puts the droplet's SSH keys in root's authorized_keys before
# user data runs; the deploy user gets the same keys.
install -d -m 0700 -o "$DEPLOY_USER" -g "$DEPLOY_USER" "/home/$DEPLOY_USER/.ssh"
if [ -s /root/.ssh/authorized_keys ]; then
  install -m 0600 -o "$DEPLOY_USER" -g "$DEPLOY_USER" \
    /root/.ssh/authorized_keys "/home/$DEPLOY_USER/.ssh/authorized_keys"
fi

if ! id "$APP_USER" >/dev/null 2>&1; then
  adduser --system --group --home "/var/lib/$APP_USER" "$APP_USER"
fi

# ---- [ ssh ] ---------------------------------------------------------------

# Only lock out root once the deploy user can log in. KexAlgorithms is left
# unset so OpenSSH's post-quantum defaults (mlkem768x25519-sha256) apply.
if [ -s "/home/$DEPLOY_USER/.ssh/authorized_keys" ]; then
  cat > /etc/ssh/sshd_config.d/00-hardening.conf <<EOF
PermitRootLogin no
PasswordAuthentication no
KbdInteractiveAuthentication no
PubkeyAuthentication yes
AllowUsers $DEPLOY_USER
EOF
  sshd -t
  systemctl restart ssh
else
  echo "WARNING: no SSH keys found for root; SSH hardening skipped." >&2
fi

# ---- [ firewall ] ----------------------------------------------------------

ufw default deny incoming
ufw default allow outgoing
ufw allow 22/tcp
ufw allow 80/tcp
ufw allow 443/tcp
ufw allow 443/udp
ufw --force enable

# ---- [ app ] ---------------------------------------------------------------

install -d -m 0755 -o "$APP_USER" -g "$APP_USER" "$APP_DIR"
if [ ! -d "$APP_DIR/.git" ]; then
  sudo -u "$APP_USER" git clone --branch "$REPO_BRANCH" "$REPO_URL" "$APP_DIR"
fi
sudo -u "$APP_USER" -H bash -c "cd '$APP_DIR' && npm ci --omit=dev"

if [ ! -f "$APP_DIR/settings.js" ]; then
  cat > "$APP_DIR/settings.js" <<EOF
exports.port = $APP_PORT;
exports.authorEmail = "$AUTHOR_EMAIL";
exports.siteUrl = "$SITE_URL";
exports.trustProxy = "loopback";
// exports.mailTransport = { host: "smtp.example.com", port: 587, auth: { user: "", pass: "" } };
EOF
  chown "$APP_USER:$APP_USER" "$APP_DIR/settings.js"
  chmod 0640 "$APP_DIR/settings.js"
fi

install -m 0644 "$APP_DIR/deploy/cwsite.service" /etc/systemd/system/cwsite.service
install -m 0755 "$APP_DIR/deploy/update.sh" /usr/local/bin/cwsite-update
systemctl daemon-reload
systemctl enable --now cwsite

install -m 0644 "$APP_DIR/deploy/Caddyfile" /etc/caddy/Caddyfile
caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile
systemctl enable caddy
systemctl reload-or-restart caddy

touch /var/lib/cwsite-bootstrap.done
echo "cwsite bootstrap finished"
