#!/bin/bash
set -e

mkdir -p ./data/library ./data/postgres ./cache

# Only generate/set values if they don't already exist in .env (re-run safe)
grep -q "^DB_PASSWORD=" .env 2>/dev/null || echo DB_PASSWORD=$(openssl rand -base64 18 ; echo;) >> .env
grep -q "^DB_USERNAME=" .env 2>/dev/null || echo DB_USERNAME=immich >> .env
grep -q "^DB_DATABASE_NAME=" .env 2>/dev/null || echo DB_DATABASE_NAME=immich >> .env
grep -q "^IMMICH_VERSION=" .env 2>/dev/null || echo IMMICH_VERSION=v4 >> .env
grep -q "^UPLOAD_LOCATION=" .env 2>/dev/null || echo UPLOAD_LOCATION=./data/library >> .env
grep -q "^DB_DATA_LOCATION=" .env 2>/dev/null || echo DB_DATA_LOCATION=./data/postgres >> .env

echo "Starting Immich..."
docker compose up -d

echo "Immich is starting. Manual steps remain: see README.md"
echo "- Log in with LLDAP users via tinyauth OIDC"
echo "- Add Nextcloud photos as an external library"
