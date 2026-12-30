#!/bin/bash
# Download custom components into Home Assistant's config directory.
#
# Usage: bash update_integrations.sh     (from this folder, or any cwd)
#
# Always fetches the LATEST release of every integration in the list below,
# replaces the installed copy, and restarts Home Assistant if it is running.
# Re-run this script to update. To add more integrations, append a line to
# INTEGRATIONS with the format:
#
#   name|repo|kind|asset|subdir
#
#   name   directory name under custom_components/ (and the manifest dir)
#   repo   GitHub owner/repo
#   kind   "asset"  = download a release asset file
#          "source" = download the latest release's source tarball
#   asset  release asset file name (asset kind only, empty for source)
#   subdir  component path inside the archive, "." if the archive root IS
#          the component (a top-level wrapper dir is detected automatically)
#
# Latest releases are resolved via the github.com /releases/latest redirect,
# not the GitHub API — no rate limits and no token required.
#
# Optional env:
#   HA_DATA        override the HA config dir (default ./homeassistant/data)
set -e

cd "$(dirname "$0")"

HA_DATA="${HA_DATA:-./homeassistant/data}"
CUSTOM_COMPONENTS="$HA_DATA/custom_components"

INTEGRATIONS=(
  # HACS: release asset hacs.zip, archive root is the component itself
  "hacs|hacs/integration|asset|hacs.zip|."
  # Panasonic Comfort Cloud: no release assets, use the source tarball
  "panasonic_cc|sockless-coding/panasonic_cc|source||custom_components/panasonic_cc"
)

SUDO=sudo
[ "$(id -u)" -eq 0 ] && SUDO=

missing=()
for cmd in curl unzip tar; do
  command -v "$cmd" >/dev/null 2>&1 || missing+=("$cmd")
done
if [ "${#missing[@]}" -gt 0 ]; then
  $SUDO apt update
  $SUDO apt install -y "${missing[@]}"
fi

TMP_BASE=$(mktemp -d)
trap 'rm -rf "$TMP_BASE"' EXIT

for entry in "${INTEGRATIONS[@]}"; do
  IFS='|' read -r name repo kind asset subdir <<< "$entry"
  echo "=== $name ($repo) ==="

  # Resolve the latest release tag via the /releases/latest redirect.
  location=$(curl -fsSI "https://github.com/$repo/releases/latest" | grep -i '^location:' | tr -d '\r')
  tag=${location##*/tag/}
  if [ -z "$tag" ] || [ "$tag" = "$location" ]; then
    echo "ERROR: could not resolve latest release for $repo" >&2
    exit 1
  fi

  if [ "$kind" = "asset" ]; then
    url="https://github.com/$repo/releases/latest/download/$asset"
  else
    url="https://codeload.github.com/$repo/tar.gz/refs/tags/$tag"
  fi

  tmp="$TMP_BASE/$name"
  mkdir -p "$tmp/extract"
  if ! curl -fsSL "$url" -o "$tmp/archive"; then
    echo "ERROR: download failed for $name: $url" >&2
    exit 1
  fi

  if [ "$kind" = "asset" ] && [[ "$asset" == *.zip ]]; then
    unzip -q "$tmp/archive" -d "$tmp/extract"
  else
    tar -xzf "$tmp/archive" -C "$tmp/extract"
  fi

  if [ "$subdir" = "." ]; then
    src="$tmp/extract"
  else
    src=$(find "$tmp/extract" -type d -path "*/$subdir" -print -quit)
  fi
  if [ -z "$src" ] || [ ! -f "$src/manifest.json" ]; then
    echo "ERROR: no component with manifest.json found for $name in $url" >&2
    exit 1
  fi

  dest="$CUSTOM_COMPONENTS/$name"
  # Files are owned by 1000:1000 after the first run, so replacement may
  # need the same escalation as the chown below (e.g. re-run by another user).
  $SUDO rm -rf "$dest"
  $SUDO mkdir -p "$CUSTOM_COMPONENTS"
  $SUDO cp -r "$src" "$dest"
  echo "Installed $name $tag -> $dest"
done

# ha/docker-compose.yml runs Home Assistant as PUID/PGID 1000
$SUDO chown -R 1000:1000 "$CUSTOM_COMPONENTS"

if command -v docker >/dev/null 2>&1 && docker ps --format '{{.Names}}' 2>/dev/null | grep -qx homeassistant; then
  docker compose restart homeassistant
  echo "Home Assistant restarted with the new integrations."
else
  echo "Restart Home Assistant to load the integrations (docker compose up -d in ha/)."
fi
