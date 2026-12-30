#!/bin/bash
set -e

mkdir -p ./homeassistant/data

cp ./vendor/lldap-ha-auth.sh ./homeassistant/data/lldap-ha-auth.sh
chmod +x ./homeassistant/data/lldap-ha-auth.sh

CONFIG=./homeassistant/data/configuration.yaml

if [ -f "$CONFIG" ] && grep -qF "command: /config/lldap-ha-auth.sh" "$CONFIG"; then
    echo "LLDAP auth is already configured."
    exit 0
fi

if [ -f "$CONFIG" ] && grep -q "^homeassistant:" "$CONFIG"; then
    echo "WARNING: $CONFIG already has a homeassistant: section." >&2
    echo "Merge the auth_providers block from this script manually, then restart HA." >&2
    exit 1
fi

if [ ! -s "$CONFIG" ]; then
    printf 'default_config:\n' > "$CONFIG"
fi
cat >> "$CONFIG" <<'EOL'

homeassistant:
  auth_providers:
    - type: homeassistant
    - type: command_line
      command: /config/lldap-ha-auth.sh
      args: ["http://lldap:17170", "homeassistant_user", "homeassistant_admin", "homeassistant_local"]
      meta: true
EOL

echo "LLDAP auth configured. Restart Home Assistant to apply."
