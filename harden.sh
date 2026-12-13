#!/usr/bin/env bash
# One-time server preparation for a fresh Debian/Ubuntu DigitalOcean droplet.
# Run as root:   sudo ./harden.sh admin-keys.txt
#
#   * installs Docker, fail2ban, ufw, gettext-base (envsubst), automatic security updates
#   * installs every sysadmin's SSH public key (one per line in admin-keys.txt)
#   * turns OFF SSH password logins - refuses to do so if no key is installed,
#     so you cannot lock yourself out
#   * opens only the firewall ports the stack needs
set -euo pipefail

[ "$(id -u)" -eq 0 ] || { echo "Run as root (sudo)."; exit 1; }
KEYFILE="${1:-admin-keys.txt}"
HERE="$(cd "$(dirname "$0")" && pwd)"

echo "==> Installing packages"
export DEBIAN_FRONTEND=noninteractive
apt-get update -y
apt-get install -y ca-certificates curl gettext-base fail2ban ufw unattended-upgrades python3 openssl

if ! command -v docker >/dev/null; then
  echo "==> Installing Docker (official convenience script)"
  curl -fsSL https://get.docker.com | sh
fi
systemctl enable --now docker

echo "==> Installing sysadmin SSH keys from $KEYFILE"
install -d -m 700 /root/.ssh
touch /root/.ssh/authorized_keys
chmod 600 /root/.ssh/authorized_keys
if [ -f "$KEYFILE" ]; then
  while IFS= read -r line; do
    case "$line" in ''|\#*) continue ;; esac
    grep -qxF "$line" /root/.ssh/authorized_keys || echo "$line" >> /root/.ssh/authorized_keys
  done < "$KEYFILE"
fi

if ! grep -qE '^(ssh-|ecdsa-|sk-)' /root/.ssh/authorized_keys; then
  echo "ERROR: no SSH public key is installed for root, so I will NOT disable password login."
  echo "       Put each admin's public key (one per line) in $KEYFILE and re-run."
  exit 1
fi

echo "==> Disabling SSH password authentication"
# Named 00- so it wins over cloud-init's 50-cloud-init.conf (sshd uses the FIRST value it sees).
cat > /etc/ssh/sshd_config.d/00-escape-hatch.conf <<'EOF'
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin prohibit-password
PubkeyAuthentication yes
EOF
sshd -t
systemctl reload ssh 2>/dev/null || systemctl reload sshd
echo "    effective: $(sshd -T | grep -i '^passwordauthentication')"

echo "==> Firewall"
ufw --force reset >/dev/null
ufw default deny incoming
ufw default allow outgoing
ufw limit 22/tcp
ufw allow 80/tcp
ufw allow 443/tcp
ufw allow 64738/tcp      # Mumble
ufw allow 64738/udp
ufw allow 7881/tcp       # Element Call media (TCP fallback)
ufw allow 50100:50200/udp # Element Call media
ufw --force enable

echo "==> Automatic security updates"
dpkg-reconfigure -f noninteractive unattended-upgrades || true

echo
echo "Done. BEFORE closing this terminal, open a second terminal and confirm you can still"
echo "SSH in with your key. Then run ./setup.sh from $HERE"
