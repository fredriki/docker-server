#!/bin/bash
set -e

mkdir -p ./homeassistant/data

curl -fsSL https://raw.githubusercontent.com/lldap/lldap/main/example_configs/lldap-ha-auth.sh \
  -o ./homeassistant/data/lldap-ha-auth.sh
chmod +x ./homeassistant/data/lldap-ha-auth.sh

CONFIG=./homeassistant/data/configuration.yaml

if [ -f "$CONFIG" ] && grep -q "^homeassistant:" "$CONFIG"; then
    echo "WARNING: $CONFIG already has a homeassistant: section."
    echo "Merge the auth_providers block from this script manually, then restart HA."
else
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
fi

echo "LLDAP auth configured. Restart Home Assistant to apply."
