#!/usr/bin/env bash
# Creates the things that live INSIDE the running services. Safe to re-run.
#   * Matrix admin account
#   * registration token == the friend code (unlimited uses)
#   * "General" space + #general room, linked, and joined automatically by new users
#   * Mumble channels: Music, Teleconference
#
#   ./bootstrap.sh                 normal run
#   ./bootstrap.sh --revoke CODE   delete an old friend code (after changing FRIEND_CODE)
set -euo pipefail
cd "$(dirname "$0")"
set -a; . ./.env; set +a

NET=escape-hatch_default
SYN=http://synapse:8008
CURL_IMG=curlimages/curl:8.10.1

c()    { docker run --rm --network "$NET" "$CURL_IMG" -sS "$@"; }
jget() { python3 -c 'import sys,json
try: d=json.load(sys.stdin)
except Exception: d={}
print(d.get(sys.argv[1],""))' "$1"; }
urlq() { python3 -c 'import sys,urllib.parse; print(urllib.parse.quote(sys.argv[1], safe=""))' "$1"; }
say()  { echo "==> $*" >&2; }

say "Waiting for Synapse"
for _ in $(seq 1 60); do
  c -f "$SYN/health" >/dev/null 2>&1 && break
  sleep 3
done
c -f "$SYN/health" >/dev/null 2>&1 || { echo "Synapse did not become healthy. Try: docker compose logs synapse"; exit 1; }

say "Creating admin account @${MATRIX_ADMIN_USER}:${DOMAIN} (ignored if it exists)"
docker compose exec -T synapse register_new_matrix_user \
  -c /data/homeserver.yaml -u "$MATRIX_ADMIN_USER" -p "$MATRIX_ADMIN_PASSWORD" -a \
  http://localhost:8008 >/dev/null 2>&1 || echo "    (already exists)" >&2

LOGIN_BODY=$(python3 -c 'import json,os
print(json.dumps({"type":"m.login.password","identifier":{"type":"m.id.user","user":os.environ["MATRIX_ADMIN_USER"]},"password":os.environ["MATRIX_ADMIN_PASSWORD"]}))')
TOKEN=$(c -X POST -H 'Content-Type: application/json' -d "$LOGIN_BODY" "$SYN/_matrix/client/v3/login" | jget access_token)
[ -n "$TOKEN" ] || { echo "Could not log in as the admin. Check MATRIX_ADMIN_PASSWORD in .env."; exit 1; }
AUTH=(-H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json')

# ---- optional: revoke an old friend code -----------------------------------
if [ "${1:-}" = "--revoke" ]; then
  [ -n "${2:-}" ] || { echo "usage: ./bootstrap.sh --revoke OLD_CODE"; exit 1; }
  c -X DELETE "${AUTH[@]}" "$SYN/_synapse/admin/v1/registration_tokens/$(urlq "$2")" >/dev/null
  say "Revoked old code. (Mumble uses the code in .env, so it changes when you re-run ./setup.sh.)"
  exit 0
fi

# ---- friend code as an unlimited registration token ------------------------
say "Registering the friend code as the Matrix sign-up token"
TBODY=$(python3 -c 'import json,os; print(json.dumps({"token":os.environ["FRIEND_CODE"],"uses_allowed":None}))')
TRESP=$(c -X POST "${AUTH[@]}" -d "$TBODY" "$SYN/_synapse/admin/v1/registration_tokens/new")
if [ "$(printf '%s' "$TRESP" | jget token)" = "$FRIEND_CODE" ]; then
  echo "    created" >&2
elif printf '%s' "$TRESP" | grep -qi 'already'; then
  echo "    already registered" >&2
else
  echo "    unexpected response: $TRESP" >&2
fi

# ---- General space + room --------------------------------------------------
alias_to_id() { c "${AUTH[@]}" "$SYN/_matrix/client/v3/directory/room/%23$1%3A${DOMAIN}" | jget room_id; }

mkbody() {  # name alias topic is_space
  NAME="$1" ALIAS="$2" TOPIC="$3" ISSPACE="$4" python3 -c 'import json,os
b={"name":os.environ["NAME"],"room_alias_name":os.environ["ALIAS"],"topic":os.environ["TOPIC"],
   "preset":"public_chat","visibility":"private"}
if os.environ["ISSPACE"]=="1":
    b["creation_content"]={"type":"m.space"}
    b["power_level_content_override"]={"events_default":100,"invite":0}
print(json.dumps(b))'
}

ensure_room() {  # name alias topic is_space  -> prints room id
  local id; id=$(alias_to_id "$2")
  if [ -z "$id" ]; then
    id=$(c -X POST "${AUTH[@]}" -d "$(mkbody "$1" "$2" "$3" "$4")" "$SYN/_matrix/client/v3/createRoom" | jget room_id)
    [ -n "$id" ] && echo "    created #$2:${DOMAIN}" >&2
  else
    echo "    #$2:${DOMAIN} already exists" >&2
  fi
  printf '%s' "$id"
}

say "Creating the General space and #general room"
SPACE_ID=$(ensure_room "General" "general-space" "Everything for our community" 1)
ROOM_ID=$(ensure_room "general" "general" "Welcome! Say hi." 0)

if [ -n "$SPACE_ID" ] && [ -n "$ROOM_ID" ]; then
  VIA=$(python3 -c 'import json,os; print(json.dumps({"via":[os.environ["DOMAIN"]],"suggested":True,"auto_join":True}))')
  PAR=$(python3 -c 'import json,os; print(json.dumps({"via":[os.environ["DOMAIN"]],"canonical":True}))')
  c -X PUT "${AUTH[@]}" -d "$VIA" "$SYN/_matrix/client/v3/rooms/$(urlq "$SPACE_ID")/state/m.space.child/$(urlq "$ROOM_ID")" >/dev/null
  c -X PUT "${AUTH[@]}" -d "$PAR" "$SYN/_matrix/client/v3/rooms/$(urlq "$ROOM_ID")/state/m.space.parent/$(urlq "$SPACE_ID")" >/dev/null
  echo "    #general linked into the General space" >&2
else
  echo "    WARNING: could not create/find the space or room; new users will not be auto-joined." >&2
fi

# ---- Mumble channels -------------------------------------------------------
say "Creating Mumble channels (Music, Teleconference)"
ok=0
for attempt in 1 2 3 4; do
  if docker run --rm --network "$NET" \
       -e MUMBLE_HOST=mumble -e MUMBLE_PORT=64738 \
       -e MUMBLE_SUPERUSER_PASSWORD="$MUMBLE_SUPERUSER_PASSWORD" \
       -v "$PWD/scripts/create-mumble-channels.py:/app.py:ro" \
       python:3.11-slim sh -c 'apt-get update -qq && apt-get install -y -qq libopus0 >/dev/null && pip install -q pymumble && python /app.py' >&2; then
    ok=1; break
  fi
  echo "    attempt $attempt failed, retrying in 10s" >&2; sleep 10
done
if [ "$ok" -ne 1 ]; then
  echo "    Could not create channels automatically. Manual fallback: connect with a Mumble" >&2
  echo "    client as user SuperUser (password in .env), right-click Root > Add sub-channel." >&2
fi

say "Bootstrap finished"
