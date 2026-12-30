#!/bin/bash

set -e
umask 077

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/.." && pwd)"
AUTH_DIR="$REPO_ROOT/auth"
IMMICH_DIR="$SCRIPT_DIR"
AUTH_ENV="$AUTH_DIR/.env"
IMMICH_ENV="$IMMICH_DIR/.env"
OVERRIDE_NAME="docker-compose.oidc.yml"

fail() {
  echo "ERROR: $*" >&2
  exit 1
}

env_get() {
  local file="$1" key="$2"
  [ -f "$file" ] || return 0
  grep -E "^${key}=" "$file" | tail -n 1 | cut -d= -f2- |
    sed -e 's/^"//' -e 's/"$//' -e "s/^'//" -e "s/'$//" || true
}

env_set() {
  local file="$1" key="$2" value="$3"
  local tmp="${file}.tmp"
  touch "$file"
  grep -v "^${key}=" "$file" > "$tmp" || true
  chmod 600 "$tmp"
  mv "$tmp" "$file"
  printf '%s=%s\n' "$key" "$value" >> "$file"
  chmod 600 "$file"
}

ensure_env() {
  local file="$1"
  if [ ! -f "$file" ]; then
    if [ -f "$REPO_ROOT/common.env" ]; then
      cp "$REPO_ROOT/common.env" "$file"
    else
      : > "$file"
    fi
    chmod 600 "$file"
  fi
}

enable_oidc_override() {
  local current
  current=$(env_get "$AUTH_ENV" COMPOSE_FILE)
  if [ -z "$current" ]; then
    current="docker-compose.yml"
  fi
  case ":${current}:" in
    *":${OVERRIDE_NAME}:"*) return 0 ;;
  esac
  env_set "$AUTH_ENV" COMPOSE_FILE "${current}:${OVERRIDE_NAME}"
}

container_running() {
  local status
  status=$(docker inspect -f '{{.State.Running}}' "$1" 2>/dev/null || true)
  [ "$status" = "true" ]
}

[ -f "$AUTH_DIR/docker-compose.yml" ] || fail "Missing $AUTH_DIR/docker-compose.yml"
[ -f "$AUTH_DIR/$OVERRIDE_NAME" ] || fail "Missing $AUTH_DIR/$OVERRIDE_NAME"
[ -f "$IMMICH_DIR/docker-compose.yml" ] || fail "Missing $IMMICH_DIR/docker-compose.yml"

ensure_env "$AUTH_ENV"
ensure_env "$IMMICH_ENV"

MYDOMAIN=$(env_get "$AUTH_ENV" MYDOMAIN)
if [ -z "$MYDOMAIN" ]; then
  MYDOMAIN=$(env_get "$REPO_ROOT/common.env" MYDOMAIN)
fi
if [ -z "$MYDOMAIN" ]; then
  MYDOMAIN=$(env_get "$IMMICH_ENV" MYDOMAIN)
fi
[ -n "$MYDOMAIN" ] || fail "MYDOMAIN is not set. Run the top-level install.sh first or set it in auth/.env."
[[ "$MYDOMAIN" =~ ^[A-Za-z0-9.-]+$ ]] || fail "MYDOMAIN contains unsupported characters."

container_running immich_server || fail "immich_server is not running. Start Immich and create the first local admin before enabling OIDC."

if ! container_running tinyauth; then
  echo "Starting the authentication stack..."
  (cd "$AUTH_DIR" && docker compose up -d)
fi
container_running tinyauth || fail "tinyauth did not start. Check 'docker logs tinyauth'."

if grep -q 'TINYAUTH_OIDC_' "$AUTH_DIR/docker-compose.yml"; then
  echo "WARNING: $AUTH_DIR/docker-compose.yml contains manual OIDC entries. The override will be used; remove the old entries to avoid duplicate configuration." >&2
fi

KEY_DIR="$AUTH_DIR/tinyauth"
PRIVATE_KEY="$KEY_DIR/tinyauth_oidc_key"
PUBLIC_KEY="$PRIVATE_KEY.pub"
mkdir -p "$KEY_DIR"

if [ -e "$PRIVATE_KEY" ] || [ -e "$PUBLIC_KEY" ]; then
  [ -f "$PRIVATE_KEY" ] && [ -f "$PUBLIC_KEY" ] || fail "Incomplete OIDC key pair in $KEY_DIR. Restore both keys or move them away with sudo before rerunning."
else
  echo "Generating the tinyauth OIDC signing key..."
  openssl genrsa -traditional -out "$PRIVATE_KEY.tmp" 2048 2>/dev/null
  openssl rsa -pubout -in "$PRIVATE_KEY.tmp" -out "$PUBLIC_KEY.tmp" 2>/dev/null
  mv "$PRIVATE_KEY.tmp" "$PRIVATE_KEY"
  mv "$PUBLIC_KEY.tmp" "$PUBLIC_KEY"
fi
sudo chmod 600 "$PRIVATE_KEY"
sudo chmod 644 "$PUBLIC_KEY"
sudo chown -R 1000:1000 "$KEY_DIR"
sudo chmod 755 "$KEY_DIR"

CLIENT_ID_KEY="TINYAUTH_OIDC_CLIENTS_IMMICH_CLIENTID"
CLIENT_SECRET_KEY="TINYAUTH_OIDC_CLIENTS_IMMICH_CLIENTSECRET"
client_id=$(env_get "$AUTH_ENV" "$CLIENT_ID_KEY")
client_secret=$(env_get "$AUTH_ENV" "$CLIENT_SECRET_KEY")

if [ -z "$client_id" ] || [ -z "$client_secret" ]; then
  if [ -n "$client_id" ] || [ -n "$client_secret" ]; then
    fail "Incomplete Immich client credentials in $AUTH_ENV. Restore both values or remove both before rerunning."
  fi
  echo "Creating the tinyauth OIDC client for Immich..."
  if ! client_output=$(docker exec tinyauth tinyauth oidc create immich); then
    fail "Could not create the Immich OIDC client. Check 'docker logs tinyauth'."
  fi
  client_id=$(printf '%s\n' "$client_output" | sed -n 's/^Client ID: //p' | tail -n 1)
  client_secret=$(printf '%s\n' "$client_output" | sed -n 's/^Client Secret: //p' | tail -n 1)
  unset client_output
  [ -n "$client_id" ] && [ -n "$client_secret" ] || fail "Could not parse the tinyauth client credentials."
fi

[[ "$client_id" =~ ^[A-Za-z0-9-]+$ ]] || fail "The OIDC client ID contains unsupported characters."
[[ "$client_secret" =~ ^[A-Za-z0-9_-]+$ ]] || fail "The OIDC client secret contains unsupported characters."

env_set "$AUTH_ENV" "$CLIENT_ID_KEY" "$client_id"
env_set "$AUTH_ENV" "$CLIENT_SECRET_KEY" "$client_secret"
enable_oidc_override

echo "Restarting tinyauth with OIDC configuration..."
(cd "$AUTH_DIR" && docker compose up -d --force-recreate tinyauth)
container_running tinyauth || fail "tinyauth is not running after reconfiguration. Check 'docker logs tinyauth'."

issuer_url="https://tinyauth.${MYDOMAIN}"
echo "Checking issuer reachability from immich_server..."
issuer_ok=false
for attempt in 1 2 3 4 5; do
  if docker exec immich_server node -e "fetch('${issuer_url}/.well-known/openid-configuration', { signal: AbortSignal.timeout(10000) }).then(r => process.exit(r.ok ? 0 : 1)).catch(() => process.exit(1))" >/dev/null 2>&1; then
    issuer_ok=true
    break
  fi
  if [ "$attempt" -lt 5 ]; then
    sleep 3
  fi
done
if [ "$issuer_ok" != true ]; then
  fail "immich_server cannot reach $issuer_url. Check 'docker logs tinyauth' and configure split-horizon DNS or hairpin NAT, then rerun this script."
fi

env_set "$IMMICH_ENV" IMMICH_CONFIG_OAUTH_ENABLED true
env_set "$IMMICH_ENV" IMMICH_CONFIG_OAUTH_ISSUER_URL "$issuer_url"
env_set "$IMMICH_ENV" IMMICH_CONFIG_OAUTH_CLIENT_ID "$client_id"
env_set "$IMMICH_ENV" IMMICH_CONFIG_OAUTH_CLIENT_SECRET "$client_secret"
env_set "$IMMICH_ENV" IMMICH_CONFIG_OAUTH_SCOPE '"openid email profile"'
env_set "$IMMICH_ENV" IMMICH_CONFIG_OAUTH_AUTO_REGISTER true
env_set "$IMMICH_ENV" IMMICH_CONFIG_OAUTH_BUTTON_TEXT '"Login with LLDAP"'
env_set "$IMMICH_ENV" IMMICH_CONFIG_OAUTH_AUTO_LAUNCH false
env_set "$IMMICH_ENV" IMMICH_CONFIG_OAUTH_SIGNING_ALGORITHM RS256
env_set "$IMMICH_ENV" IMMICH_CONFIG_OAUTH_TOKEN_ENDPOINT_AUTH_METHOD client_secret_post

echo "Restarting the Immich server..."
(cd "$IMMICH_DIR" && docker compose up -d --force-recreate immich-server)
unset client_secret

echo "OIDC setup complete. Use 'Login with LLDAP' on the Immich login page."
echo "Local password login remains available. New OIDC users are not administrators by default; keep the first local admin for recovery."
