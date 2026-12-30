#!/bin/bash
set -e

mkdir -p ./data/library ./data/postgres ./data/empty-photos ./cache ./ml-model-cache ./redis

# Containers run as 1000:1000 (rootless); host dirs must be owned by that user
sudo chown -R 1000:1000 ./data ./cache ./ml-model-cache ./redis

# Only generate/set values if they don't already exist in .env (re-run safe)
grep -q "^DB_PASSWORD=" .env 2>/dev/null || echo DB_PASSWORD=$(openssl rand -base64 18 ; echo;) >> .env
grep -q "^DB_USERNAME=" .env 2>/dev/null || echo DB_USERNAME=immich >> .env
grep -q "^DB_DATABASE_NAME=" .env 2>/dev/null || echo DB_DATABASE_NAME=immich >> .env
grep -q "^IMMICH_VERSION=" .env 2>/dev/null || echo IMMICH_VERSION=v4 >> .env
grep -q "^UPLOAD_LOCATION=" .env 2>/dev/null || echo UPLOAD_LOCATION=./data/library >> .env
grep -q "^DB_DATA_LOCATION=" .env 2>/dev/null || echo DB_DATA_LOCATION=./data/postgres >> .env

# Optional: index one Nextcloud user's Photos folder (mounted read-only at /nextcloud).
# Until this is set, the mount points at an empty directory (least privilege).
if ! grep -q "^NEXTCLOUD_PHOTOS_LOCATION=" .env 2>/dev/null; then
    read -p 'Nextcloud username whose Photos folder Immich should index (empty to skip): ' nc_user
    if [ -n "$nc_user" ]; then
        echo "NEXTCLOUD_PHOTOS_LOCATION=./../cloud/nextcloud/data/${nc_user}/files/Photos" >> .env
    else
        # Record the skip so re-runs don't prompt again; empty value still
        # resolves to the empty-photos default in docker-compose.yml.
        echo "NEXTCLOUD_PHOTOS_LOCATION=" >> .env
    fi
fi

echo "Starting Immich..."
docker compose up -d

echo "Immich is starting. Manual steps remain: see README.md"
echo "- Log in with LLDAP users via tinyauth OIDC"
echo "- Add Nextcloud photos as an external library"
