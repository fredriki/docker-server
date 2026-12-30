# Immich

Photo backup/search stack: `immich-server`, `immich-machine-learning`, Postgres (VectorChord) and Valkey.

All containers run **rootless** as `1000:1000` with `no-new-privileges` and `cap_drop: NET_RAW`
(Immich's official rootless hardening). `install.sh` chowns the host data dirs accordingly.
`immich-server` additionally joins group **33 (www-data)** so it can read Nextcloud's
group-readable files — see [Photos from Nextcloud](#photos-from-nextcloud-external-library).

Images are pinned to a **major version** via `IMMICH_VERSION` (default `v4`, set in `.env` by `install.sh`).
Database migrations are one-way: read the [release notes](https://github.com/immich-app/immich/releases)
before changing `IMMICH_VERSION` or the Postgres image, and back up the database first.
Note that the Postgres/VectorChord image is pinned **exactly** and does not float with the major
tag: a minor v4.x release can still require a newer database image, so check the release notes
on every update, not just major ones.
The first scan (face recognition / smart search) is CPU-heavy; optional hardware acceleration
is available via image tags (`-cuda`, `-rocm`, `-openvino`, `-armnn`, `-rknn`).

## How user mapping works

- An **Immich admin** creates each external library and chooses its **owner** (an Immich user)
  and its **import path**. Every asset in that library belongs to that owner and appears in
  their timeline.
- Mapping Nextcloud users to Immich users is therefore **manual, one library per person**:
  a library owned by Alice with import path `/nextcloud/alice/files/Photos`, another owned
  by Bob with `/nextcloud/bob/files/Photos`. Usernames do not need to match; the admin
  makes the association at creation time. There is no automatic sync of Nextcloud users
  or shares.
- Immich reads files **directly from disk** — no WebDAV, no Nextcloud login. Nextcloud's
  sharing and access controls are **bypassed**; the mount scope is the only boundary.
- Other Immich users see these photos only if the owner shares an album containing them.
- Only Immich **admins** can create external libraries; regular users cannot add import
  paths or browse the mount. An admin can point a library at any path in the container;
  the whole Nextcloud data dir is mounted read-only so every user's folder can be mapped
  (deliberate multi-user choice, see below).

## Log in with LLDAP users (tinyauth OIDC)

Immich has no native LDAP support; it authenticates via OAuth/OIDC. tinyauth (v5.1+) is an
OpenID Certified provider backed by LLDAP, so your LLDAP users can log in without any extra
identity server. This is **not** forward-auth, so the Immich mobile app works.
Env var names below were verified against tinyauth's `.env.example` and `OIDCClientConfig`;
list values are comma-separated (paerser's default slice separator).

1. Start the auth stack: `cd auth && docker compose up -d`
2. Generate an OIDC **signing keypair** (RS256, Immich's default algorithm). tinyauth has no
   key-generation command — keys are provided as files. `./tinyauth` is mounted at `/config`
   in the tinyauth container and is gitignored:
   ```bash
   cd auth
   mkdir -p tinyauth
   openssl genpkey -algorithm RSA -out tinyauth/tinyauth_oidc_key -pkeyopt rsa_keygen_bits:2048
   openssl rsa -in tinyauth/tinyauth_oidc_key -pubout -out tinyauth/tinyauth_oidc_key.pub
   chmod 600 tinyauth/tinyauth_oidc_key
   ```
3. Create an OIDC client and save the printed credentials:
   ```bash
   docker exec tinyauth tinyauth oidc create immich
   ```
4. Add the key paths and client to `auth/.env` (replace `<domain>` with your `MYDOMAIN`):
   ```bash
   TINYAUTH_OIDC_PRIVATEKEYPATH=/config/tinyauth_oidc_key
   TINYAUTH_OIDC_PUBLICKEYPATH=/config/tinyauth_oidc_key.pub
   TINYAUTH_OIDC_CLIENTS_IMMICH_CLIENTID=<client-id-from-step-3>
   TINYAUTH_OIDC_CLIENTS_IMMICH_CLIENTSECRET=<client-secret-from-step-3>
   TINYAUTH_OIDC_CLIENTS_IMMICH_NAME=Immich
   TINYAUTH_OIDC_CLIENTS_IMMICH_TRUSTEDREDIRECTURIS=https://immich.<domain>/auth/login,https://immich.<domain>/user-settings,app.immich:///oauth-callback
   TINYAUTH_OIDC_CLIENTS_IMMICH_TRUSTED=true
   ```
5. Add the matching entries to the tinyauth service `environment:` in `auth/docker-compose.yml`:
   ```yaml
   - TINYAUTH_OIDC_PRIVATEKEYPATH=${TINYAUTH_OIDC_PRIVATEKEYPATH}
   - TINYAUTH_OIDC_PUBLICKEYPATH=${TINYAUTH_OIDC_PUBLICKEYPATH}
   - TINYAUTH_OIDC_CLIENTS_IMMICH_CLIENTID=${TINYAUTH_OIDC_CLIENTS_IMMICH_CLIENTID}
   - TINYAUTH_OIDC_CLIENTS_IMMICH_CLIENTSECRET=${TINYAUTH_OIDC_CLIENTS_IMMICH_CLIENTSECRET}
   - TINYAUTH_OIDC_CLIENTS_IMMICH_NAME=${TINYAUTH_OIDC_CLIENTS_IMMICH_NAME}
   - TINYAUTH_OIDC_CLIENTS_IMMICH_TRUSTEDREDIRECTURIS=${TINYAUTH_OIDC_CLIENTS_IMMICH_TRUSTEDREDIRECTURIS}
   - TINYAUTH_OIDC_CLIENTS_IMMICH_TRUSTED=${TINYAUTH_OIDC_CLIENTS_IMMICH_TRUSTED}
   ```
   Then `docker compose up -d tinyauth` from `auth/`.
   - If mobile app login fails, replace `app.immich:///oauth-callback` with
     `https://immich.<domain>/api/oauth/mobile-redirect` and set Immich's
     **Mobile Redirect URI Override** (admin settings) to the same URL.
   - tinyauth config changes often between releases; verify the exact env names and key
     format against https://tinyauth.app/docs if the above does not work.
6. In Immich: **Administration → Settings → OAuth**:
   - **Enabled**: on
   - **Issuer URL**: `https://tinyauth.<domain>` — this matches tinyauth's existing
     `TINYAUTH_APPURL`, which tinyauth uses as its OIDC issuer (serves
     `/.well-known/openid-configuration`)
   - **Client ID / Client Secret**: from step 3
   - **Scope**: `openid email profile`
   - **Auto Register**: on — the first LLDAP login creates the Immich user
   - **Button Text**: e.g. `Login with LLDAP`
   - **Auto Launch**: optional, skips the Immich login page
   - **Hairpin NAT**: Immich's server exchanges tokens with the issuer URL *server-side*.
     If your router has no NAT loopback, `https://tinyauth.<domain>` is unreachable from
     inside your network — use split-horizon DNS (internal record pointing at your
     reverse proxy) or the login will fail after the redirect.
7. The **first registered Immich user becomes admin** — make sure your own account is first.
   Keep a local admin account as break-glass in case OIDC is misconfigured.

## Photos from Nextcloud (external library)

The **whole Nextcloud data dir** is mounted read-only at `/nextcloud`:

```yaml
- ${NEXTCLOUD_DATA_LOCATION:-./../cloud/nextcloud/data}:/nextcloud:ro
```

- This is a deliberate multi-user choice: the Immich admin maps **each user's folder to
  each Immich user** via separate external libraries (see above). Everything under
  `cloud/nextcloud/data` is visible inside `immich-server` (group-33 read), including
  other users' folders, trash, versions, the instance log and app data — so import paths
  should point at the specific `files/Photos` subfolder, never the data root.
- Override the host path with `NEXTCLOUD_DATA_LOCATION` in `immich/.env` if your data
  dir lives elsewhere.
- Upgrading from the earlier single-folder mount: `NEXTCLOUD_PHOTOS_LOCATION` is no
  longer used — remove it from `immich/.env`; the whole data dir is mounted instead.

Setup in Immich: **Administration → External Libraries → Create Library**,
choose the **owner**, and use import path **`/nextcloud/<nextcloud-username>/files/Photos`**.
Create one library per user. Scan via **Scan All Libraries** or wait for the periodic
scan; newly synced photos appear on the next scan.

### Permissions (www-data)

Nextcloud's official image runs PHP as **www-data (UID/GID 33)**, so your photos are typically
owned `33:33` with group-read permissions (`0640` files, `0750`/`0770` dirs). Rootless Immich
(UID 1000) could not read those on its own — that is why `immich-server` joins **group 33**
(`group_add`). Requirements:

- For **each user being indexed**, every parent directory from `cloud/nextcloud/data`
  down to their `Photos` folder must be **group-33 traversable** (`x`), and the files
  **group-33 readable** (`r`).
- Verify from the host: `namei -l cloud/nextcloud/data/<user>/files/Photos`
- Verify from the container: `docker exec immich_server ls /nextcloud` lists all user
  folders; `docker exec immich_server ls /nextcloud/<user>/files/Photos` must show photos.

If your permissions differ, the alternative is host ACLs instead of group membership:

```bash
sudo setfacl -m u:1000:x cloud/nextcloud/data cloud/nextcloud/data/<user> cloud/nextcloud/data/<user>/files
sudo setfacl -R -m u:1000:rX cloud/nextcloud/data/<user>/files/Photos
sudo setfacl -R -d -m u:1000:rX cloud/nextcloud/data/<user>/files/Photos   # default for new syncs
```

### Caveats

- Read-only mount: Immich cannot write XMP sidecars next to the photos; edits (favorites,
  descriptions) live in Immich's database.
- Deleting a photo in Nextcloud removes it from Immich on the next scan.
- An unreadable directory silently results in an empty scan.
- The whole data dir is visible to `immich-server` and its admin (accepted trade-off for
  multi-user mapping); choose import paths carefully to exclude trash and versions.
- Per Immich's docs, do not use external libraries as the only copy of your photos —
  Nextcloud (and your backups) remain the source of truth.
- Host-level note: anyone with Docker control on the host can mount any host path into a
  container (docker group ≈ root). Also, `sec/` already mounts `cloud/nextcloud/data`
  read-only for CrowdSec log parsing.
