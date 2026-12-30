# Immich

Photo backup/search stack: `immich-server`, `immich-machine-learning`, Postgres (VectorChord) and Valkey.

Images are pinned to a **major version** via `IMMICH_VERSION` (default `v4`, set in `.env` by `install.sh`).
Database migrations are one-way: read the [release notes](https://github.com/immich-app/immich/releases)
before changing `IMMICH_VERSION` or the Postgres image, and back up the database first.
The first scan (face recognition / smart search) is CPU-heavy; optional hardware acceleration
is available via image tags (`-cuda`, `-rocm`, `-openvino`, `-armnn`, `-rknn`).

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

`immich-server` mounts `../cloud/nextcloud/data` at `/nextcloud`, **read-only**. Originals stay
in Nextcloud; Immich indexes them in place and picks up newly synced photos on the next scan.

1. Immich: **Administration → External Libraries → Create Library**
2. **Owner**: the user who should see the photos
3. **Import path**: `/nextcloud/<nextcloud-username>/files/Photos`
   (point at the specific synced folder, not the whole data dir, so trash/versions are excluded)
4. Scan via **Scan All Libraries** or wait for the periodic scan.

Caveats:
- Read-only mount: Immich cannot write XMP sidecars next to the photos; edits (favorites,
  descriptions) live in Immich's database.
- Deleting a photo in Nextcloud removes it from Immich on the next scan.
- The container must be able to read every parent directory; an unreadable directory
  silently results in an empty scan.
- Per Immich's docs, do not use external libraries as the only copy of your photos —
  Nextcloud (and your backups) remain the source of truth.
