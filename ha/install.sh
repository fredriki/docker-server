#!/bin/bash
set -e

mkdir -p ./homeassistant/data

cp ./vendor/lldap-ha-auth.sh ./homeassistant/data/lldap-ha-auth.sh
chmod +x ./homeassistant/data/lldap-ha-auth.sh

CONFIG=./homeassistant/data/configuration.yaml

ensure_proxy_config() {
    if [ -f "$CONFIG" ] && grep -q "^http:" "$CONFIG"; then
        return 0
    fi

    local subnets subnet
    if ! subnets=$(docker network inspect proxy --format '{{range .IPAM.Config}}{{.Subnet}}{{"\n"}}{{end}}'); then
        echo "ERROR: Could not inspect Docker network 'proxy'." >&2
        return 1
    fi
    if [ -z "$subnets" ]; then
        echo "ERROR: Docker network 'proxy' has no subnets." >&2
        return 1
    fi

    if [ ! -s "$CONFIG" ]; then
        printf 'default_config:\n' > "$CONFIG"
    fi
    {
        printf '\nhttp:\n'
        printf '  use_x_forwarded_for: true\n'
        printf '  trusted_proxies:\n'
        while IFS= read -r subnet; do
            [ -z "$subnet" ] || printf '    - "%s"\n' "$subnet"
        done <<< "$subnets"
    } >> "$CONFIG"
    echo "Reverse proxy configuration added to $CONFIG."
}

if [ -f "$CONFIG" ] && grep -qF "command: /config/lldap-ha-auth.sh" "$CONFIG"; then
    ensure_proxy_config
    echo "LLDAP auth is already configured."
    exit 0
fi

if [ -f "$CONFIG" ] && grep -q "^homeassistant:" "$CONFIG"; then
    echo "WARNING: $CONFIG already has a homeassistant: section." >&2
    echo "Merge the auth_providers block from this script manually, then restart HA." >&2
    exit 1
fi

ensure_proxy_config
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
