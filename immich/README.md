# Immich

Photo backup/search stack: `immich-server`, `immich-machine-learning`, Postgres (VectorChord) and Valkey.

All containers run **rootless** as `1000:1000` with `no-new-privileges` and `cap_drop: NET_RAW`
(Immich's official rootless hardening). `install.sh` chowns the host data dirs accordingly.
`immich-server` additionally joins group **33 (www-data)** so it can read Nextcloud's
group-readable files — see [Photos from Nextcloud](#photos-from-nextcloud-external-library).

Images are pinned to a **major version** via `IMMICH_VERSION` (default `v4`, set in `.env` by `install.sh`).
Database migrations are one-way: read the [release notes](https://github.com/immich-app/immich/releases)
before changing `IMMICH_VERSION` or the Postgres image, and back up the database first.
The first scan (face recognition / smart search) is CPU-heavy; optional hardware acceleration
is available via image tags (`-cuda`, `-rocm`, `-openvino`, `-armnn`, `-rknn`).

## How user mapping works

- An **Immich admin** creates each external library and chooses its **owner** (an Immich user)
  and its **import path**. Every asset in that library belongs to that owner and appears in
  their timeline.
- Mapping Nextcloud users to Immich users is therefore **manual, one library per person**:
  a library owned by Alice with import path `/nextcloud` (Alice's Photos folder), another
  owned by Bob with his own mount. Usernames do not need to match; the admin makes the
  association at creation time. There is no automatic sync of Nextcloud users or shares.
- Immich reads files **directly from disk** — no WebDAV, no Nextcloud login. Nextcloud's
  sharing and access controls are **bypassed**; the mount scope is the only boundary.
- Other Immich users see these photos only if the owner shares an album containing them.
- Only Immich **admins** can create external libraries; regular users cannot add import
  paths or browse the mount. Note that an admin can point a library at any path in the
  container, which is why the mount is scoped to a single Photos folder (below).

## Log in with LLDAP users (tinyauth OIDC)

Immich has no native LDAP support; it authenticates via OAuth/OIDC. tinyauth (v5.1+) is an
OpenID Certified provider backed by LLDAP, so your LLDAP users can log in without any extra
identity server. This is **not** forward-auth, so the Immich mobile app works.

1. Start the auth stack: `cd auth && docker compose up -d`
2. Create an OIDC client and save the printed credentials:
   ```bash
   docker exec tinyauth tinyauth oidc create immich
   ```
3. Add the client to `auth/.env` (replace `<domain>` with your `MYDOMAIN`):
   ```bash
   TINYAUTH_OIDC_CLIENTS_IMMICH_CLIENTID=<client-id-from-step-2>
   TINYAUTH_OIDC_CLIENTS_IMMICH_CLIENTSECRET=<client-secret-from-step-2>
   TINYAUTH_OIDC_CLIENTS_IMMICH_NAME=Immich
   TINYAUTH_OIDC_CLIENTS_IMMICH_TRUSTEDREDIRECTURIS=https://immich.<domain>/auth/login,https://immich.<domain>/user-settings,app.immich:///oauth-callback
   TINYAUTH_OIDC_CLIENTS_IMMICH_TRUSTED=true
   ```
4. Add the matching entries to the tinyauth service `environment:` in `auth/docker-compose.yml`:
   ```yaml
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
   - tinyauth config changes often between releases; verify the exact env names against
     https://tinyauth.app/docs if the above does not work.
5. In Immich: **Administration → Settings → OAuth**:
   - **Enabled**: on
   - **Issuer URL**: `https://tinyauth.<domain>` (must serve `/.well-known/openid-configuration`)
   - **Client ID / Client Secret**: from step 2
   - **Scope**: `openid email profile`
   - **Auto Register**: on — the first LLDAP login creates the Immich user
   - **Button Text**: e.g. `Login with LLDAP`
   - **Auto Launch**: optional, skips the Immich login page
   - **Hairpin NAT**: Immich's server exchanges tokens with the issuer URL *server-side*.
     If your router has no NAT loopback, `https://tinyauth.<domain>` is unreachable from
     inside your network — use split-horizon DNS (internal record pointing at your
     reverse proxy) or the login will fail after the redirect.
6. The **first registered Immich user becomes admin** — make sure your own account is first.
   Keep a local admin account as break-glass in case OIDC is misconfigured.

## Photos from Nextcloud (external library)

Only **one user's Photos folder** is mounted, read-only, at `/nextcloud`:

```yaml
- ${NEXTCLOUD_PHOTOS_LOCATION:-./data/empty-photos}:/nextcloud:ro
```

- `install.sh` asks for the Nextcloud username and sets
  `NEXTCLOUD_PHOTOS_LOCATION=./../cloud/nextcloud/data/<user>/files/Photos` in `immich/.env`.
- Until that variable is set, the mount points at `./data/empty-photos` — an **empty
  directory**, so nothing of Nextcloud is visible by default (least privilege).
- To index more users later, add more mounts (e.g. `/nextcloud-bob`) and one library each.

Setup in Immich: **Administration → External Libraries → Create Library**,
choose the **owner**, and use import path **`/nextcloud`** (which is the host's
`.../files/Photos` folder). Scan via **Scan All Libraries** or wait for the periodic scan;
newly synced photos appear on the next scan.

### Permissions (www-data)

Nextcloud's official image runs PHP as **www-data (UID/GID 33)**, so your photos are typically
owned `33:33` with group-read permissions (`0640` files, `0750`/`0770` dirs). Rootless Immich
(UID 1000) could not read those on its own — that is why `immich-server` joins **group 33**
(`group_add`). Requirements:

- Every parent directory from `cloud/nextcloud/data` down to `Photos` must be
  **group-33 traversable** (`x`), and the files **group-33 readable** (`r`).
- Verify from the host: `namei -l cloud/nextcloud/data/<user>/files/Photos`
- Verify from the container: `docker exec immich_server ls /nextcloud`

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
- Per Immich's docs, do not use external libraries as the only copy of your photos —
  Nextcloud (and your backups) remain the source of truth.
- Host-level note: anyone with Docker control on the host can mount any host path into a
  container (docker group ≈ root). Also, `sec/` already mounts `cloud/nextcloud/data`
  read-only for CrowdSec log parsing.
