#!/bin/bash
set -e

echo "Installing CrowdSec firewall bouncer on the host..."
sudo apt update
sudo apt install -y crowdsec-firewall-bouncer
sudo tee /etc/crowdsec/bouncers/crowdsec-firewall-bouncer.yaml > /dev/null <<EOL
api_key: ""
api_url: "http://localhost:8080"
mode: iptables
iptables_chain: CROWDSEC
log_mode: file
log_level: info
EOL

mkdir -p ./crowdsec/config ./crowdsec/data

echo "Starting CrowdSec container..."
docker compose up -d crowdsec
until docker exec crowdsec cscli lapi status >/dev/null 2>&1; do
    sleep 1
    echo -n "."
done

# Delete any existing bouncer first so re-runs generate a fresh key
# (the config file above is rewritten with an empty key on every run).
docker exec crowdsec cscli bouncers delete crowdsec-firewall-bouncer >/dev/null 2>&1 || true
CROWDSEC_BOUNCER_KEY=$(docker exec crowdsec cscli bouncers add crowdsec-firewall-bouncer | grep -oE '[a-zA-Z0-9+/]{40,}')
if [ -z "$CROWDSEC_BOUNCER_KEY" ]; then
    echo "ERROR: Failed to generate CrowdSec bouncer API key."
    exit 1
fi

sudo sed -i "s|api_key: \"\"|api_key: \"$CROWDSEC_BOUNCER_KEY\"|" /etc/crowdsec/bouncers/crowdsec-firewall-bouncer.yaml
sudo systemctl enable crowdsec-firewall-bouncer
sudo systemctl restart crowdsec-firewall-bouncer

echo "Starting remaining sec services..."
docker compose up -d
echo "CrowdSec firewall bouncer is active on the host."
