# docker-server
Repository for docker-compose files and setup for my docker server.

The goal is to be able to run install.sh on a new machine and have everything setup automatically.

New users should only be added to lldap, as well as access via groups.

Certificate generation is not included in this, but one wildcard certificate for the domain 
is expected to be provided where certbot usually puts them.

## Installation
Start with running install.sh


## Components

### Scripts

#### install.sh
Super simple thing asking for domain-name
- It will install dependencies.
- It will create a common.env file for containers installations script to use further on as docker .env-file.
- It will run install.sh in each folder if it exists.

Some parts will ask for a admin password for different services...

#### manage.sh
Helper script for fixing certs, starting/stopping/updating all the containers.

#### create_template_service.sh
To ease creating new services.

#### ha/update_integrations.sh
Downloads and extracts the latest HACS release into Home Assistant's
`custom_components` (required on Home Assistant Container/Docker, where the
Marketplace is not included). Re-run to update; extend the `INTEGRATIONS`
list in the script to add more zip-based components. Further integrations,
such as Panasonic Comfort Cloud, can be installed through HACS.

### Proxy
Traefik as reverse-proxy and a docker-socket proxy.

### Auth
LLDAP combined with Tinyauth. Use with traefik middleware.

### Immich
Photo library with LLDAP login (via tinyauth OIDC) and Nextcloud photos as a read-only
external library. Some manual setup steps are required — see `immich/README.md`.


## TODO
- [x] LLDAP
- [x] Tinyauth
- [x] Traefik
- [x] LLDAP and Tinyauth talking
- [x] Tinyauth as middleware auth
- [-] Wiki
- [-] Testing adding wiki group in lldap and have that as access rule
- [ ] Testing install.sh and the whole shabang as it is
- [ ] Password manager with LDAP connection (Vaultwarden?)
- [ ] Nextcloud LDAP automatic integration during install
- [ ] Email server
- [ ] Add media stack
- [ ] Add linux iso downloader to media stack
- [ ] Add VPN for iso downloader
- [ ] Enable update of common.env and .env in install-scripts
- [ ] Add homepage


## Style notes
One can see in the create_template_service.sh how naming in general is.

Important to differantiate services and container/images implementing them.

For example, wiki is the service, wikmd is the image implementing the service.
Folder is therefore named wiki, but wikmd data is in folder named wikmd.

## Licensing

This version and subsequent versions of the repository are licensed under [GNU GPL v3](LICENSE). Earlier releases remain available under the [MIT license](LICENSES/MIT.txt); rights already granted under MIT are not revoked.

Third-party components and contributions retain their original licenses and copyright notices. The vendored LLDAP Home Assistant auth script is GPLv3; see [ha/vendor/README.md](ha/vendor/README.md) and [ha/vendor/LICENSE-lldap.txt](ha/vendor/LICENSE-lldap.txt).
