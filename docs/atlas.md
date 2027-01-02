# Atlas

Atlas keeps `nix-auto-sync-update` as its sole automatic deployment service.
The installed pre-migration generation still follows main. Follow the
[cutover procedure](releases.md#first-rollout) before merging or enabling
updates. The new timer follows the protected `forge-release` branch.

Before the first rollout, check [Attic's DNS, bucket and recovery prerequisites](attic.md).
The cache uses a dedicated PostgreSQL database included in the nightly dump.

## Deploying

The Atlas recipe requires a clean HEAD equal to both `origin/main` and
`origin/forge-release`. It aborts when an auto-update
or scheduled reboot is active, and pauses `nix-auto-sync-update.timer` while
deploy-rs runs. It restarts the timer after a successful deployment or a
preflight abort, unless the timer was already stopped before the deploy (a timer
systemd marked failed is restarted). If deploy-rs itself fails, the recipe stops
the timer again so it cannot retry the same failed release, and later
deploys keep it stopped too; once that stop succeeds the recipe prints the
command that starts it again, and if the stop fails it says so and the timer may
run. A stopped timer starts again when Atlas boots, so a hold that must survive
a reboot needs the maintenance marker below.

After a kernel change the updater arms a reboot up to 12 hours later, which
blocks manual deployment. Automatic updates leave the countdown intact.
With separate authorization, finish the reboot or cancel the pending
reboot with `ssh atlas sudo systemctl stop nix-auto-sync-update-reboot.timer`
and deploy before the next updater run, which re-arms it if the activated
kernel, initrd or modules still differ from the booted generation.

deploy-rs connects to Atlas as `lisa`, which `modules/hosts/atlas/system.nix`
makes a trusted Nix user. On a freshly installed Atlas, let its auto-updater
apply the approved release once, then confirm before the first deploy-rs run:

```sh
ssh atlas 'nix config show trusted-users'
```

## Auto-updater

The manual recipe acquires the updater lock before creating
`/run/forge-manual`. `systemd.tmpfiles` pre-creates `/var/lib/forge` (`0700`)
before the first timer run. The timer checks `/run/forge-manual`,
`/var/lib/forge/hold` and every configured `services.autoSyncUpdate.holdPaths`
marker (including `/var/lib/postgresql/.forge-maintenance`) both as systemd unit
conditions and under lock before building; `forge-activate` rechecks those same
markers under `/run/forge-activation.lock` immediately before switching. An
interrupted automatic switch or rollback leaves `/var/lib/forge/hold`. Check
[recovery](releases.md#stop-recover-and-resume)
before removing either. The updater verifies ancestry from both the checkout
and `/etc/forge/revision`, prepares Tack for the exact SHA via
`packages/tack-patched.nix`, roots the candidate, and uses the same profile
transaction as Comin. A failure during activation restores the previous profile
and attempts its switch again.
Database contents and migrations require separate recovery.

The fetch URL must match `https://github.com/LisaScheers/Forge.git` exactly,
including for the optional initial clone. Verify it before cutover. A different
origin fails before fetching.

The updater's checkout is `/etc/nix-darwin` on Atlas too; the name predates
NixOS hosts, and moving the live checkout is not worth a migration.

systemd loads the Atlas updater's `/run/agenix/auto-sync-update-env`
(`EnvironmentFile=`), so it holds plain `KEY=value` lines and never runs as
shell code: `AUTO_SYNC_SMTP_URL`, `AUTO_SYNC_SMTP_USERNAME`,
`AUTO_SYNC_SMTP_PASSWORD`, `AUTO_SYNC_SMTP_FROM`, `AUTO_SYNC_SMTP_TO` and
`AUTO_SYNC_SMTP_REQUIRE_TLS` for failure mail, and `AUTO_SYNC_GIT_TOKEN`,
`AUTO_SYNC_GIT_USERNAME`, `AUTO_SYNC_GIT_AUTH_HEADER` or
`AUTO_SYNC_GIT_REPOSITORY_URL` for Git access. Use systemd's format: quotes are
stripped, and `export` and `$` expansion are not supported. systemd skips lines
that are not assignments, and when the file exists but provides no SMTP URL, any
run that needs to send mail fails visibly (and a failed rebuild keeps its own
exit status). The updater only fast-forwards to `origin/forge-release`: if the Atlas
checkout has local commits, every run fails and mails until the checkout is
reset to `origin/forge-release`. The journal has the same reason even if mail fails. Keep
the commits on a branch before resetting:

```sh
# Needs passwordless sudo on Atlas, as deploy-rs already does.
ssh atlas sudo journalctl -u nix-auto-sync-update -n 50
# Saves the local commits to a branch, then resets. Nothing is changed if the
# checkout has uncommitted changes or the branch cannot be created.
ssh atlas 'git() { sudo git -c safe.directory=/etc/nix-darwin -C /etc/nix-darwin "$@"; }
  changes="$(git status --porcelain)" || exit 1
  if [ -n "$changes" ]; then
    echo "Uncommitted changes; handle them first." >&2
    exit 1
  else
    test "$(git branch --show-current)" = forge-release &&
      git fetch origin refs/heads/forge-release:refs/remotes/origin/forge-release &&
      git branch "atlas-local-$(date +%Y%m%d-%H%M%S)" && git reset --hard origin/forge-release
  fi'
```

## Maintenance and PostgreSQL

For an approved database maintenance window, first create the root-owned marker
that prevents updater runs, including across reboots, then apply Atlas with its
updater timer left stopped:

```sh
ssh atlas sudo touch /var/lib/postgresql/.forge-maintenance
just deploy-maintenance
```

Keep the marker and timer hold until migration and recovery checks pass; then
remove the marker and restart `nix-auto-sync-update.timer` explicitly. Creating
`/var/lib/postgresql/.forge-maintenance` while a build is already in flight
still aborts activation under lock without creating a recovery hold
(`/var/lib/forge/hold`), covered by `checks.x86_64-linux.auto-sync-update-rebuild`.

Atlas's PostgreSQL major and data directory are pinned in
`modules/services/postgresql/atlas.nix`. Its scheduled `pg_dumpall` backup covers
cluster roles and every database except `matrix-synapse`, `mautrix-discord` and
`pluralmatrix`, which are intentionally unbacked
([Matrix after SEC-Hive](sec-hive-matrix.md)). The existing Uptime Kuma probe
reports completion.

Atlas dumps at 03:00 UTC and Nook copies the dump at 04:30 UTC, into
`/srv/disks/western-digital-hdd/backups/atlas-postgresql/all-<UTC date>.sql.zstd`
(`modules/services/postgresql/offsite.nix`; `checks.postgresql-backup-schedule`
keeps both timers in UTC). Nook checks each copy with `zstd --test` before
keeping it and deletes copies dated more than 14 days before the current UTC date. It logs in as `postgres` with a
key that Atlas restricts to printing the dump; the private half is
`secrets/nook/atlas-backup-pull-key.age`. A failed copy fails
`postgresql-backup-pull.service` on Nook and leaves the previous copies alone.
Atlas serves the dump only if it was written on the current UTC day, so a
failed or missed nightly dump also fails the copy. Each successful copy reports to Uptime Kuma
([Uptime Kuma](uptime-kuma.md)).
To check when the latest copy arrived and whether the last run succeeded:

```sh
ssh nook 'sudo ls -lt /srv/disks/western-digital-hdd/backups/atlas-postgresql | head -3'
ssh nook 'systemctl status postgresql-backup-pull.service'
```

Atlas uses PostgreSQL 18 at `/var/lib/postgresql/18`. Startup requires its
`PG_VERSION` and `.forge-upgrade-complete` marker; create the marker only after a
successful `pg_upgrade` or a verified full restore. Keep the PostgreSQL 16
directory and its system generation for recovery. Returning to it after new
writes requires reconciling those writes or restoring a current backup.

## Rebuilding Atlas

Take the newest copy from Nook (above), or copy Atlas's latest dump if Atlas is
still reachable. Then:

1. Restore the old `/etc/ssh/ssh_host_ed25519_key` pair, which agenix decrypts
   with. With a new key instead, put its public half in
   `modules/security/agenix/pubkeys.nix` (`hosts.atlas`) and run
   `just secret-rekey` before deploying; otherwise no Atlas secret decrypts.
   Nook pins that key for its backup pull, so deploy Nook after Atlas and
   confirm the next pull with `systemctl status postgresql-backup-pull.service`.
2. Before the Forge configuration first boots or activates, create the
   maintenance marker, `/var/lib/postgresql/.forge-maintenance`, so the updater
   stays held throughout.
3. PostgreSQL refuses to start until
   `/var/lib/postgresql/18/.forge-upgrade-complete` exists. Copy the newest
   dump from Nook's root-only backup directory to Atlas, then restore it with
   the script that `modules/services/postgresql/upgrade-test.nix` tests:

   ```sh
   # From Vega in bash; pick the newest all-<date>.sql.zstd. pipefail stops a
   # failed read on Nook from reaching the restore.
   set -o pipefail
   ssh nook 'sudo cat /srv/disks/western-digital-hdd/backups/atlas-postgresql/all-<date>.sql.zstd' |
     ssh atlas 'sudo install -m 0600 /dev/stdin /root/all.sql.zstd' &&
     ssh atlas sudo forge-postgresql-restore /root/all.sql.zstd
   ```

   It tests the archive first, refuses an existing cluster, restores into a new
   one through a private socket with TCP off, and creates the marker only after
   the restore, a check that `postgres` is a superuser that can log in and that
   `authentik`, `postplan` and `forgejo` (Atlas's declared databases minus the
   unbacked Matrix ones) came back, and a clean shutdown all succeed. It
   bootstraps with a uniquely named role, left unable to log in, so a later dump
   restores too. If it fails, move the incomplete cluster aside before trying
   again:

   ```sh
   sudo mv /var/lib/postgresql/18 "/var/lib/postgresql/18.failed-$(date +%s)"
   ```

   The Matrix databases are not in the dump; see
   [Matrix after SEC-Hive](sec-hive-matrix.md).
4. Reboot Atlas with the maintenance marker still in place. PostgreSQL failed
   while its marker was missing, and the services that need it were skipped;
   starting PostgreSQL by hand would not start them again. After the reboot,
   check `systemctl --failed`,
   `systemctl is-active postgresql authentik forgejo postplan matrix-synapse mautrix-discord`
   and the Uptime Kuma probes, then release the hold as described under
   [Maintenance and PostgreSQL](#maintenance-and-postgresql).
