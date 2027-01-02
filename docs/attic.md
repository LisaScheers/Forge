# Attic on Atlas

[Attic](https://github.com/zhaofengli/attic) serves the private `forge` cache at
`https://cache.bylisa.dev/forge`. Nginx terminates HTTPS and streams uploads
to `127.0.0.1:8480`. Attic checks the host and authenticates clients itself.
Keep Authentik and interactive browser challenges off this endpoint.

Atlas uses the pinned Nixpkgs module and PostgreSQL 18 over the local socket.
The private Hetzner bucket `lisa-nix-cache` holds the compressed chunks in
`nbg1`. The 4 MiB target chunk size limits requests for large build outputs.
The default retention period is 30 days. Let Attic collect unused chunks.
An independent bucket expiry policy can break paths that still have valid
metadata.

Only Lisa and Atlas can decrypt `secrets/atlas/atticd-env.age`. It holds
the S3 access key, secret key and Attic JWT signing key. Keep it root-only.
The Nix signing key for the cache lives in PostgreSQL and is distinct from
the JWT key. GitHub only needs scoped tokens and the **public** Nix key.

## First rollout

These are production operations requiring explicit approval. The migration
builds and tests without a live cache.

1. Confirm the bucket is dedicated and private. Check the S3 key's effective
   permissions. [Hetzner S3 keys](https://docs.hetzner.com/storage/object-storage/getting-started/generating-s3-keys/)
   are project-wide by default. Isolate the project or use bucket policies
   before granting access to a project with other data. Attic needs object
   reads, uploads, multipart operations and deletion for garbage collection.
2. Point `cache.bylisa.dev` directly at Atlas, using DNS-only records so
   proxy upload limits do not truncate large NARs. Follow the
   [Atlas rollout and maintenance procedure](releases.md#first-rollout).
   Check ACME, `nginx`, `postgresql` and `atticd`. An unauthenticated GET
   to `/forge/nix-cache-info` must return 401. Monitor this response and
   certificate expiry in Uptime Kuma. Also check a real push and pull before
   enabling CI, since 401 alone cannot demonstrate bucket access.
3. From the approved checkout, create the private cache once. The short-lived
   bootstrap token stays in a temporary directory. If the cache already
   exists, inspect it instead of creating it again.

   ```bash
   (
     set -euo pipefail
     umask 077
     client=$(nix build --no-link --print-out-paths .#attic-client)
     tmp=$(mktemp -d)
     trap 'rm -rf "$tmp"' EXIT
     export XDG_CONFIG_HOME="$tmp"
     mkdir "$tmp/attic"
     ssh atlas sudo atticd-atticadm make-token --sub bootstrap --validity 10m \
       --create-cache forge --pull forge > "$tmp/token"
     printf '[servers.atlas]\nendpoint = "https://cache.bylisa.dev/"\ntoken-file = "%s/token"\n' \
       "$tmp" > "$tmp/attic/config.toml"
     "$client/bin/attic" cache create atlas:forge
     "$client/bin/attic" cache info atlas:forge
   )
   ```

   Confirm `Public: false`. Record the entire `forge:…` public key and
   compare it with the key obtained via a trusted Atlas connection before
   configuring client trust.

## Seed Aurora from Vega

After confirming the private cache and its key, an operator can seed the
exact reviewed Aurora Viewer build from Vega. Run from that checkout with
approval to publish. The command stops if the output is absent or damaged.
It sends only the application. Its runtime libraries come from the usual
Nix substituters.

```bash
(
  set -euo pipefail
  just prepare
  viewer=$(nix eval --raw --no-write-lock-file .#packages.aarch64-darwin.aurora-viewer.outPath)
  nix-store --verify-path "$viewer"
  client=$(nix build --no-link --no-write-lock-file --print-out-paths .#attic-client)
  token=$(ssh atlas sudo atticd-atticadm make-token --sub vega-seed --validity 10m --pull forge --push forge)
  ATTIC_TOKEN="$token" PATH="$client/bin:$PATH" bash .github/scripts/attic.sh push "$viewer"
)
```

Verify a signed download on a fresh runner. Do not copy objects into the
bucket directly. Attic maintains the metadata and signs the cache entries.

## GitHub Actions

Only the final public Zed and Aurora Viewer applications are eligible. The separate Cargo
dependency export still uses the scoped GitHub Actions cache. No machine,
home, SDK, private font, calibration input or recursive closure is uploaded.
Keep this cache limited to redistributable outputs. Workflows with a reader
token can download everything in it.

1. Create a GitHub environment named `attic-publish` restricted to the
   **main branch only**, with no tag pattern. Never put the writer in the
   repository secrets or the `public-build` environment.
2. Issue scoped tokens with `sudo atticd-atticadm make-token` on Atlas.
   Transfer stdout directly to the respective environment secret without
   logging it. Renew before expiration.

   | Environment | Secret | Token arguments |
   | --- | --- | --- |
   | public-build and attic-publish | ATTIC_READ_TOKEN | `--sub github-reader --validity 90d --pull forge` |
   | attic-publish only | ATTIC_PUSH_TOKEN | `--sub github-writer --validity 30d --pull forge --push forge` |

3. Set the repository variable `ATTIC_PUBLIC_KEY` to the verified public
   key last. This opts in the Zed application and Vega system jobs. A missing read token, a miss or an
   unavailable cache leaves the ordinary build in place. Lix checks signatures
   with a per-command key and temporary netrc. No runner-wide trust is installed.
   This also disables the GitHub Actions caches for both applications.
   The Zed job passes its verified output to Vega as a same-run artifact.
4. Only a protected main push after the Vega system target succeeds may run
   the optional upload. The writer uses `--no-closure`. PRs, lock updates,
   manual runs and release validation cannot publish. Verify a later run
   copies both applications from Atlas and the full Vega build passes. Cache uploads
   confer no release authority.

## Recovery

Remove `ATTIC_PUBLIC_KEY` to disable Attic access for new runs. Cancel any
in-flight publisher before maintenance. Remove the environment secrets when
retiring access. Rotating the server JWT key invalidates outstanding tokens.
If the writer is compromised, stop trusting the cache, investigate uploads
and replace the cache signing key before restoring trust.

Atlas's [nightly dump and offsite copy](atlas.md#maintenance-and-postgresql)
include the `atticd` database, its role and private signing key. Keep the dump
protected. Retain the first verified post-install dump. A pre-install dump
lacks this database, so use the corresponding pre-Attic generation's restore
tool for that dump. For a service rollback follow the Atlas hold procedure,
restore the prior generation and leave the bucket and database intact.
Database snapshots and object storage are independent. If a restore loses
chunks or metadata, keep CI disabled and rebuild into a fresh private cache
with a new verified public key.

Run `nix build --no-link .#checks.x86_64-linux.attic` to exercise the service
in a VM with a local CA, PostgreSQL, Garage S3, Lix and disposable tokens.
