#!/bin/bash
# Bootstrap custom components in Home Assistant's config directory.
#
# Usage: bash update_integrations.sh     (from this folder, or any cwd)
#
# Downloads the LATEST release asset (zip) of every integration below and
# extracts it into homeassistant/data/custom_components/, replacing the old
# copy. Re-run this script to update. Restarts Home Assistant if running.
#
# HACS itself is required on Home Assistant Container (Docker): the
# Marketplace is not included there. Other integrations, such as Panasonic
# Comfort Cloud, can be installed afterwards through HACS.
#
# Add more zip-based integrations by appending to INTEGRATIONS:
#
#   name|repo|asset|subdir
#
#   name   directory name under custom_components/
#   repo   GitHub owner/repo
#   asset  release asset file name (zip)
#   subdir component path inside the zip, "." if the zip root IS the component
#
# Optional env:
#   HA_DATA   override the HA config dir (default ./homeassistant/data)
set -e

cd "$(dirname "$0")"

HA_DATA="${HA_DATA:-./homeassistant/data}"
CUSTOM_COMPONENTS="$HA_DATA/custom_components"

INTEGRATIONS=(
  # HACS: the hacs.zip root is the component itself
  "hacs|hacs/integration|hacs.zip|."
)

SUDO=sudo
[ "$(id -u)" -eq 0 ] && SUDO=

missing=()
for cmd in curl unzip; do
  command -v "$cmd" >/dev/null 2>&1 || missing+=("$cmd")
done
if [ "${#missing[@]}" -gt 0 ]; then
  $SUDO apt update
  $SUDO apt install -y "${missing[@]}"
fi

TMP_BASE=$(mktemp -d)
trap 'rm -rf "$TMP_BASE"' EXIT

for entry in "${INTEGRATIONS[@]}"; do
  IFS='|' read -r name repo asset subdir <<< "$entry"
  echo "=== $name ($repo) ==="

  url="https://github.com/$repo/releases/latest/download/$asset"
  tmp="$TMP_BASE/$name"
  mkdir -p "$tmp/extract"
  if ! curl -fsSL "$url" -o "$tmp/archive.zip"; then
    echo "ERROR: download failed for $name: $url" >&2
    exit 1
  fi
  unzip -q "$tmp/archive.zip" -d "$tmp/extract"

  if [ "$subdir" = "." ]; then
    src="$tmp/extract"
  else
    src=$(find "$tmp/extract" -type d -path "*/$subdir" -print -quit)
  fi
  if [ -z "$src" ] || [ ! -f "$src/manifest.json" ]; then
    echo "ERROR: no component with manifest.json found for $name" >&2
    exit 1
  fi

  dest="$CUSTOM_COMPONENTS/$name"
  # Files are owned by 1000:1000 after the first run, so replacement may
  # need the same escalation as the chown below (e.g. re-run by another user).
  $SUDO rm -rf "$dest"
  $SUDO mkdir -p "$CUSTOM_COMPONENTS"
  $SUDO cp -r "$src" "$dest"
  echo "Installed $name -> $dest"
done

# ha/docker-compose.yml runs Home Assistant as PUID/PGID 1000
$SUDO chown -R 1000:1000 "$CUSTOM_COMPONENTS"

if command -v docker >/dev/null 2>&1 && docker ps --format '{{.Names}}' 2>/dev/null | grep -qx homeassistant; then
  docker compose restart homeassistant
  echo "Home Assistant restarted with the new integrations."
else
  echo "Restart Home Assistant to load the integrations (docker compose up -d in ha/)."
fi
