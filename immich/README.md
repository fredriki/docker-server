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
OpenID Certified provider backed by LLDAP, so LLDAP users can log in without another identity
server. This is **not** forward-auth, so the Immich mobile app works.

### Automated setup

Prerequisites:

- The auth stack is configured and Immich is running.
- You have created the first **local** Immich admin. Keep this account as a break-glass login.
- `https://tinyauth.<domain>` and `https://immich.<domain>` resolve to your reverse proxy.

Then run:

```bash
cd immich
bash oidc-install.sh
```

No manual Compose edits are needed. The script:

- Generates a PKCS#1 RSA signing keypair only when absent and reuses it on later runs.
- Creates the Immich OIDC client only when credentials are absent, then reuses the same client
  ID and secret. It never prints the secret.
- Stores keys, the tinyauth database, and resources under gitignored `auth/tinyauth/`, mounted as
  `/config` in the container.
- Appends the tracked `auth/docker-compose.oidc.yml` override to `COMPOSE_FILE` in gitignored
  `auth/.env`, preserving any existing entries. Normal `docker compose` commands and `manage.sh`
  therefore include the override automatically.
- Checks OIDC discovery **from `immich_server`**, writes the OAuth settings to gitignored
  `immich/.env`, and recreates tinyauth and the Immich server.

Rerunning `bash oidc-install.sh` is safe: keys and client credentials are reused, and existing
environment entries or `COMPOSE_FILE` entries are not duplicated.

### Configuration and recovery

- Immich already loads `immich/.env`. Environment-backed OAuth properties are **locked in the web
  UI**. To change them, edit that file and recreate the server with
  `docker compose up -d --force-recreate immich-server` from `immich/`, or rerun the installer.
- Back up `auth/.env` and `auth/tinyauth/` securely (use `sudo` for the UID-1000 key files).
  Changing the client ID changes tinyauth's OIDC `sub` for users, and losing the signing keys
  invalidates existing tokens.
- Auto Register creates later OIDC users as normal Immich users, not administrators. Promote a user
  through the local admin if needed; local password login remains enabled.
- The installer tests server-side issuer discovery. If it fails, check `docker logs tinyauth` and
  configure split-horizon DNS or hairpin NAT so `immich_server` can reach
  `https://tinyauth.<domain>`, then rerun it. Browser clients must be able to resolve that name too.
- Web, user-settings, mobile custom-scheme, and HTTPS mobile redirect callbacks are trusted by the
  override. Normally no extra mobile-app configuration is needed.
- If you previously added manual `TINYAUTH_OIDC_*` entries to `auth/docker-compose.yml`, remove them
  in favor of the versioned override; the installer warns when it detects them.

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
