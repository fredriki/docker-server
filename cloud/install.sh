#!/bin/bash

# Setting nextcloud env
# random passwords
# will be stored (and possible to be read) in .env

grep -q "^MYSQL_HOST=" .env 2>/dev/null || echo MYSQL_HOST=db >> .env
grep -q "^REDIS_HOST=" .env 2>/dev/null || echo REDIS_HOST=redis >> .env
grep -q "^MYSQL_DATABASE=" .env 2>/dev/null || echo MYSQL_DATABASE=nextcloud >> .env
grep -q "^MYSQL_USER=" .env 2>/dev/null || echo MYSQL_USER=nextcloud >> .env
grep -q "^MYSQL_ROOT_PASSWORD=" .env 2>/dev/null || echo MYSQL_ROOT_PASSWORD=$(openssl rand -base64 18 ; echo;) >> .env
grep -q "^MYSQL_PASSWORD=" .env 2>/dev/null || echo MYSQL_PASSWORD=$(openssl rand -base64 18 ; echo;) >> .env

# Let user choose admin user name and password
# will also be stored readable in .env

read -p 'Admin user name: ' adm_usr
read -sp 'Admin password: ' adm_pw
echo "This can later be found in .env in the cloud folder"
grep -q "^NEXTCLOUD_ADMIN_USER=" .env 2>/dev/null || echo NEXTCLOUD_ADMIN_USER=${adm_usr} >> .env
grep -q "^NEXTCLOUD_ADMIN_PASSWORD=" .env 2>/dev/null || echo NEXTCLOUD_ADMIN_PASSWORD=${adm_pw} >> .env

# Starting nextcloud and waiting a while for DB and everything to be set up

echo "Starting docker container... please wait"
docker compose up -d
echo "Sleeping for 1 minute to be sure that nextcloud is fully started"
echo "|------------------------ sleeping ------------------------|"
for i in {1..60}
do
   sleep 1
   echo -n "."
done
echo ""

# Installing desired nextcloud packages/apps
INSTALL="docker compose exec -u www-data nextcloud php occ app:install"
${INSTALL} memories
