#!/bin/bash

set_env ()
{
    # Setting common environment stuff
    read -p 'Domain name: ' domain
    echo MYDOMAIN=${domain} > common.env
    echo "TZ=$(timedatectl show --property=Timezone --value)" >> common.env

    # Convert MYDOMAIN into the desired format
    echo BASE_DN="dc=$(echo "$domain" | sed 's/\./,dc=/g')" >> common.env

    # Copy common environment and run containers install.sh if exist
    for d in */ ; do
        cd ${d}
        # Merge common.env into .env without clobbering generated secrets
        touch .env
        while IFS='=' read -r key value; do
            [ -z "$key" ] && continue
            grep -v "^${key}=" .env > .env.tmp 2>/dev/null || true
            mv .env.tmp .env
            echo "${key}=${value}" >> .env
        done < ../common.env
        if test -f install.sh; then
            bash install.sh
        fi
        cd ..
    done
}

install_certbot ()
{
   sudo apt install certbot
}

install_docker ()
{
   sudo apt install docker.io docker-compose-v2
   sudo usermod -aG docker ${USER}
   #sudo docker network create proxy_net
}


install_general_deps ()
{
    sudo apt install openssl
}

sudo apt update
install_certbot
install_docker
install_general_deps

# Re-exec inside docker group after install_docker added us to it (fresh machines only)
# IN_DOCKER_GROUP guards against an infinite re-exec loop.
if [ -z "${IN_DOCKER_GROUP}" ] && ! id -nG | grep -qw docker; then
    SCRIPT_PATH="$(readlink -f "$0")"
    IN_DOCKER_GROUP=1 exec sg docker -c "bash \"${SCRIPT_PATH}\""
fi

set_env
