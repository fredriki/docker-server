#!/bin/bash
set -e

###############
# LLDAP STUFF #
###############

# Only generate secrets if they don't already exist in .env
grep -q "^LLDAP_JWT_SECRET=" .env 2>/dev/null || echo LLDAP_JWT_SECRET=$(openssl rand -base64 30 ; echo;) >> .env
grep -q "^LLDAP_KEY_SEED=" .env 2>/dev/null || echo LLDAP_KEY_SEED=$(openssl rand -base64 30 ; echo;) >> .env

read -sp 'LLDAP admin password: ' adm_pw
echo "This can later be found in .env in the auth folder"
grep -q "^LLDAP_LDAP_USER_PASS=" .env 2>/dev/null || echo LLDAP_LDAP_USER_PASS=${adm_pw} >> .env

# Getting variables from .env
source .env

##########################
# LLDAP + TINYAUTH STUFF #
##########################

# Creating a tinyauth user so tinyauth can talk to lldap (get users)
# This is done by starting lldap and running lldap-cli to create a user
# The user has read only

# Starting lldap only
docker compose -f docker-compose.yml -f lldap-cli-port.yml up -d lldap

# Creating password for tinyauth user
grep -q "^LLDAP_TINYAUTH_PASSWORD=" .env 2>/dev/null || echo LLDAP_TINYAUTH_PASSWORD=$(openssl rand -base64 30 ; echo;) >> .env
source .env

echo "Getting cli for lldap"
# https://github.com/Zepmann/lldap-cli?tab=readme-ov-file#requirements
sudo apt install -y curl jq sed grep coreutils

ORIG_DIR=$(pwd)
CLONE_DIR=$(mktemp -d)
git clone https://github.com/Zepmann/lldap-cli.git "$CLONE_DIR/lldap-cli"
cd "$CLONE_DIR/lldap-cli"

echo "Sleeping 10s to let LLDAP fully start"
sleep 10

eval $(./lldap-cli -D admin -w "${adm_pw}" login)
./lldap-cli user add tinyauth "tinyauth@${MYDOMAIN}" || echo "tinyauth user already exists, continuing"
# For some reason setting password in command above is not working - doing it the long way below
docker exec lldap ./lldap_set_password -b http://localhost:17170 -u tinyauth -p "${LLDAP_TINYAUTH_PASSWORD}" --admin-username admin --admin-password "${adm_pw}"

# Change between lldap_strict_readonly and lldap_password_manager depending on 
# tinyauth should be able to manage passwords
./lldap-cli user group add tinyauth lldap_strict_readonly || echo "tinyauth already in group, continuing"

groups="$(./lldap-cli group list)"
for group in homeassistant_user homeassistant_admin homeassistant_local; do
    if ! grep -qE "[[:space:]]${group}[[:space:]]*$" <<< "$groups"; then
        ./lldap-cli group add "$group"
    fi
done

admin_groups="$(./lldap-cli user group list admin)"
for group in homeassistant_user homeassistant_admin; do
    if ! grep -qE "^${group}[[:space:]]*$" <<< "$admin_groups"; then
        ./lldap-cli user group add admin "$group"
    fi
done

cd "$ORIG_DIR"
rm -rf "$CLONE_DIR"

docker compose down
