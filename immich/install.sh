#!/bin/bash
set -e

mkdir -p ./data/library ./data/postgres ./cache ./ml-model-cache ./redis

# Containers run as 1000:1000 (rootless); host dirs must be owned by that user
sudo chown -R 1000:1000 ./data ./cache ./ml-model-cache ./redis

# Only generate/set values if they don't already exist in .env (re-run safe)
grep -q "^DB_PASSWORD=" .env 2>/dev/null || echo DB_PASSWORD=$(openssl rand -base64 18 ; echo;) >> .env
grep -q "^DB_USERNAME=" .env 2>/dev/null || echo DB_USERNAME=immich >> .env
grep -q "^DB_DATABASE_NAME=" .env 2>/dev/null || echo DB_DATABASE_NAME=immich >> .env
grep -q "^IMMICH_VERSION=" .env 2>/dev/null || echo IMMICH_VERSION=v4 >> .env
grep -q "^UPLOAD_LOCATION=" .env 2>/dev/null || echo UPLOAD_LOCATION=./data/library >> .env
grep -q "^DB_DATA_LOCATION=" .env 2>/dev/null || echo DB_DATA_LOCATION=./data/postgres >> .env

# The whole Nextcloud data dir is mounted read-only at /nextcloud so the
# Immich admin can map each user's folder. Override the host path with
# NEXTCLOUD_DATA_LOCATION in .env if it lives elsewhere.

echo "Starting Immich..."
docker compose up -d

echo "Immich is starting. Next steps: see README.md"
echo "- Create the first local admin, then run 'bash oidc-install.sh' for LLDAP login"
echo "- Add Nextcloud photos as an external library"
