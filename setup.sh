#!/usr/bin/env bash
# Project Escape Hatch - first-time setup (safe to re-run).
#
#   1. fills in .env (generates any empty secrets)
#   2. renders the Synapse / Element / bot configs from the templates
#   3. creates Synapse's signing key
#   4. gets Let's Encrypt certificates (DNS must already point here!)
#   5. starts the stack, then runs bootstrap.sh (admin account, friend code,
#      General space + room, Mumble channels)
#   6. installs fail2ban rules for the login endpoints
#
# Run as root from this folder:   ./setup.sh
# Test certificates first (no rate limits):   LE_STAGING=1 ./setup.sh
set -euo pipefail
cd "$(dirname "$0")"

[ "$(id -u)" -eq 0 ] || { echo "Run as root (sudo ./setup.sh)."; exit 1; }
for tool in docker envsubst openssl python3; do
  command -v "$tool" >/dev/null || { echo "Missing '$tool'. Run ./harden.sh first."; exit 1; }
done

[ -f .env ] || { cp .env.example .env; echo "Created .env from .env.example"; }

# ---- 1. .env ---------------------------------------------------------------
rand() { openssl rand -base64 96 | tr -dc 'A-Za-z0-9' | head -c "$1"; }

fill() {  # fill NAME VALUE  -> only if NAME is empty/missing in .env
  local name="$1" value="$2"
  if grep -qE "^${name}=[^[:space:]#]" .env; then return; fi
  if grep -qE "^${name}=" .env; then
    sed -i "s|^${name}=.*|${name}=${value}|" .env
  else
    echo "${name}=${value}" >> .env
  fi
}

fill FRIEND_CODE "$(rand 16)"
fill MATRIX_ADMIN_PASSWORD "$(rand 24)"
fill POSTGRES_PASSWORD "$(rand 32)"
fill SYNAPSE_REGISTRATION_SECRET "$(rand 48)"
fill SYNAPSE_MACAROON_SECRET "$(rand 48)"
fill SYNAPSE_FORM_SECRET "$(rand 48)"
fill LIVEKIT_KEY "API$(rand 12)"
fill LIVEKIT_SECRET "$(rand 48)"
fill MUMBLE_SUPERUSER_PASSWORD "$(rand 24)"
fill BOT_WEB_PASSWORD "$(rand 20)"
chmod 600 .env

set -a; . ./.env; set +a

if [ "$DOMAIN" = "example.org" ] || [ -z "$DOMAIN" ]; then
  echo "Edit .env first: set DOMAIN (and ADMIN_EMAIL, CONTACT_EMAIL, COMMUNITY_NAME)."; exit 1
fi
if ! printf '%s' "$FRIEND_CODE" | grep -qE '^[A-Za-z0-9._~-]{8,64}$'; then
  echo "FRIEND_CODE must be 8-64 characters of letters, digits and . _ ~ -  (no spaces)."; exit 1
fi

# ---- 2. render configs -----------------------------------------------------
mkdir -p data/synapse data/rendered data/botamusique/config data/botamusique/music \
         data/certbot/conf data/certbot/www data/nginx-logs data/stickerpicker data/site

echo "==> Rendering configs"
envsubst '${DOMAIN} ${COMMUNITY_NAME}' < element/config.json.template > data/rendered/element-config.json
python3 -c 'import json,sys; json.load(open("data/rendered/element-config.json"))' \
  || { echo "Rendered Element config is not valid JSON - check COMMUNITY_NAME for quotes."; exit 1; }

envsubst '${FRIEND_CODE} ${BOT_WEB_USER} ${BOT_WEB_PASSWORD}' \
  < botamusique/configuration.ini.template > data/botamusique/config/configuration.ini

[ -f data/stickerpicker/index.html ] || cat > data/stickerpicker/index.html <<'EOF'
<!doctype html><meta charset="utf-8"><title>Stickers</title>
<p>Sticker pack not set up yet. See README, section "Sticker pack".</p>
EOF

# ---- 3. Synapse signing key + config ---------------------------------------
if [ ! -f "data/synapse/${DOMAIN}.signing.key" ]; then
  echo "==> Generating Synapse signing key"
  docker run --rm -v "$PWD/data/synapse:/data" \
    -e SYNAPSE_SERVER_NAME="$DOMAIN" -e SYNAPSE_REPORT_STATS=no \
    "ghcr.io/element-hq/synapse:${SYNAPSE_TAG}" generate
fi
envsubst '${DOMAIN} ${POSTGRES_PASSWORD} ${SYNAPSE_MACAROON_SECRET} ${SYNAPSE_FORM_SECRET} ${SYNAPSE_REGISTRATION_SECRET}' \
  < synapse/homeserver.yaml.template > data/synapse/homeserver.yaml
chown -R 991:991 data/synapse
chmod 600 data/synapse/homeserver.yaml

# ---- 4. TLS certificates ---------------------------------------------------
HOSTS="$DOMAIN chat.$DOMAIN matrix.$DOMAIN rtc.$DOMAIN voice.$DOMAIN bot.$DOMAIN stickers.$DOMAIN"
if [ ! -f "data/certbot/conf/live/${DOMAIN}/fullchain.pem" ]; then
  echo "==> Requesting certificates for: $HOSTS"
  echo "    (every name must already have a DNS record pointing at this server)"
  docker rm -f escape-hatch-acme >/dev/null 2>&1 || true
  docker run -d --rm --name escape-hatch-acme -p 80:80 \
    -v "$PWD/data/certbot/www:/usr/share/nginx/html:ro" nginx:1.27-alpine >/dev/null
  trap 'docker rm -f escape-hatch-acme >/dev/null 2>&1 || true' EXIT
  domain_args=(); for h in $HOSTS; do domain_args+=(-d "$h"); done
  staging_args=(); [ "${LE_STAGING:-0}" = "1" ] && staging_args=(--staging)
  docker run --rm \
    -v "$PWD/data/certbot/conf:/etc/letsencrypt" \
    -v "$PWD/data/certbot/www:/var/www/certbot" \
    certbot/certbot:latest certonly --webroot -w /var/www/certbot \
    --non-interactive --agree-tos -m "$ADMIN_EMAIL" "${staging_args[@]}" "${domain_args[@]}"
  docker rm -f escape-hatch-acme >/dev/null 2>&1 || true
  trap - EXIT
fi

# ---- 5. start everything ---------------------------------------------------
echo "==> Starting the stack"
# Home page: built from site/ (Hugo) into data/site/, served by the "site" container.
./build-site.sh || echo "WARNING: home page build failed; the rest of the stack will still start. Fix and run ./build-site.sh."

docker compose up -d
./bootstrap.sh

# ---- 6. fail2ban -----------------------------------------------------------
if [ -d /etc/fail2ban ]; then
  echo "==> Installing fail2ban rules"
  cp fail2ban/filter.d/*.conf /etc/fail2ban/filter.d/
  sed "s|__INSTALL_DIR__|$PWD|g" fail2ban/jail.local.template > /etc/fail2ban/jail.d/escape-hatch.local
  MLOG=/var/lib/docker/volumes/escape-hatch_mumble-data/_data/mumble-server.log
  for _ in $(seq 1 20); do [ -f "$MLOG" ] && break; sleep 3; done
  if [ ! -f "$MLOG" ]; then
    echo "    Mumble has not written its log yet; leaving the Mumble jail off."
    echo "    Re-run ./setup.sh later (after someone has connected) to enable it."
    python3 - <<'PY'
import re
p="/etc/fail2ban/jail.d/escape-hatch.local"
s=open(p).read()
s=re.sub(r"(\[escape-hatch-mumble\]\nenabled\s*=\s*)true", r"\1false", s)
open(p,"w").write(s)
PY
  fi
  systemctl enable fail2ban >/dev/null 2>&1 || true
  systemctl restart fail2ban
else
  echo "fail2ban is not installed - run ./harden.sh, then re-run ./setup.sh"
fi

touch data/.setup-done   # lets package upgrades know setup has completed once

if [ "${ESCAPE_HATCH_PKG:-0}" = "1" ]; then
  # Running from the .deb: apt keeps a copy of everything printed in
  # /var/log/apt/term.log, so never print passwords here.
  cat <<EOF

=====================================================================
 Escape Hatch is up.

   Home page        https://${DOMAIN}
   Element Web      https://chat.${DOMAIN}
   Mumble Web       https://voice.${DOMAIN}
   Mumble client    ${DOMAIN}  port 64738

 Show the friend code and admin passwords with:
     sudo escape-hatch credentials
=====================================================================
EOF
else
cat <<EOF

=====================================================================
 Escape Hatch is up.

   Home page        https://${DOMAIN}
   Element Web      https://chat.${DOMAIN}
   Mumble Web       https://voice.${DOMAIN}
   Mumble client    ${DOMAIN}  port 64738

   FRIEND CODE (Matrix sign-up + Mumble password): ${FRIEND_CODE}

   Matrix admin     @${MATRIX_ADMIN_USER}:${DOMAIN}   password: ${MATRIX_ADMIN_PASSWORD}
   Mumble SuperUser password: ${MUMBLE_SUPERUSER_PASSWORD}

 All of these are saved in .env (readable by root only). Put them in your
 group password manager, then clear this terminal.
=====================================================================
EOF
fi
