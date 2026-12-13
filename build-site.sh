#!/usr/bin/env bash
# Build the home page (Hugo, in a throwaway container) into data/site/, which the
# "site" container serves. Safe to re-run after editing anything in site/.
#   ./build-site.sh
set -euo pipefail
cd "$(dirname "$0")"
command -v docker >/dev/null || { echo "Docker is not installed."; exit 1; }
[ -f .env ] || { echo "No .env yet."; exit 1; }
set -a; . ./.env; set +a
mkdir -p data/site data/hugo
python3 - <<'PY' > data/hugo/local.toml
import json, os
q = lambda k, d: json.dumps(os.environ.get(k) or d)   # JSON strings are valid TOML strings
print("title =", q("COMMUNITY_NAME", "Our Community"))
print("[params]")
print("  domain =", q("DOMAIN", "example.org"))
print("  contactemail =", q("CONTACT_EMAIL", "friends@example.org"))
PY
echo "Building the home page..."
docker run --rm --entrypoint sh \
  -v "$PWD/site:/src:ro" -v "$PWD/data/hugo:/cfg:ro" -v "$PWD/data/site:/out" \
  "${HUGO_IMAGE:-hugomods/hugo:base-0.112.7}" \
  -c 'rm -rf /build && cp -r /src /build && hugo --source /build --config /build/hugo.toml,/cfg/local.toml --destination /out --cleanDestinationDir --minify=false'
[ -f data/site/index.html ] || { echo "Build produced no index.html" >&2; exit 1; }
echo "Home page built in data/site/"
