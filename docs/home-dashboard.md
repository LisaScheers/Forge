# Home dashboard

https://dash.bylisa.dev runs on Atlas. Press `/` to search by service, URL,
address or check name. Press Enter to open the first matching link. Choose a
category or **Needs attention** to narrow the list. Expand a status to see its
checks and when they ran. The page follows the device's light or dark theme.

Anonymous visitors see the personal site and publicly browsable Forgejo.
Authentik users also see media, home automation, identity, uptime, mail,
Minecraft, Sunshine, T3 Code, and every remaining non-group Uptime Kuma check. Application-specific
permissions still apply when opening a service. Home-only links are labeled
“Home / Tailscale”. Minecraft offers a copyable server address.

## Deployments

Sign in and open **Deployments** at `/#deployments`. All users authorized for
the private dashboard can see the machine inventory. Expand a machine to see
when each system was first observed and follow commit and comparison links.
The view is read-only. It cannot approve, trigger or roll back a deployment.

- **Running revision** comes from the active system's `etc/forge/revision`.
  A build without a Git revision, including a dirty checkout or a local
  `path:` flake, appears as **Local build**. History also shows a prefix of
  the Nix store hash so distinct local builds remain identifiable.
- **Generation** is shown only when the system profile matches the running
  system or its activation executable. A staged profile can differ. The
  reboot hint compares the running kernel, initrd and kernel modules with
  the booted system. It does not indicate a scheduled reboot.
- **Approved release** follows the exact `forge-release` branch, subject to
  the [release controls](releases.md). Atlas checks about every five minutes.
  After ten minutes without a fresh value the comparison becomes unavailable.
  **Different revision** makes no assumption about which commit is newer.
  Holds, maintenance, pending confirmation and updater failures take priority.
  Vega always uses manual activation.
- **Last known** means no fresh report in six minutes. Sleeping or disconnected
  machines report again automatically. **No report** means no observation is
  available. Asterion and Lyra are **Inactive** and excluded from the count.

The `deployment-reporter` Den aspect in
`modules/services/home-dashboard/deployments.nix` runs about every two minutes
on Atlas, Nook and Vega via systemd or launchd. It reports independently
of activation. Nook keeps the last ten observed system changes per host in
`/var/lib/forge-reports`, including observed rollbacks. Short-lived switches
between samples can be missed. The history covers system generations, not
individual applications, standalone homes or failed deployment attempts.

Reporters connect over Tailscale using TLS for `otel.local.bylisa.dev`.
Nook's nginx restricts `/forge/report` to configured peer addresses and supplies
the source address itself. Each peer can report only for its own host.
This trusts the machine, including local processes able to reach Nook from it.
Only Atlas can fetch `/forge/status`. The two exact paths use a separate
Unix socket and never enter the telemetry pipeline. Atlas caches the last
valid snapshot alongside service status and returns machine data only through
the authenticated API. A Nook outage leaves the last observations visible
with their original timestamps. No reporter needs a deployment credential.

## Service checks and access

`services/home-dashboard/catalog.json` owns service navigation and visibility.
Visibility defaults to private; only entries with `public: true` are exported
anonymously. Disabled Mastodon is excluded. A public login page alone does not
make an application's functionality public.

The Nix module in `modules/services/home-dashboard/server.nix` owns nginx, TLS,
the API, and a 30-second status timer; `auth.nix` beside it applies the Authentik
provider, and `sunshine-probe.nix` runs a probe on Nook of its LAN-only
Sunshine listener. Authentik's embedded outpost authenticates `/api/private` and `/login`.
The API listens only on a Unix socket; nginx overwrites its identity header.
Neither private links nor private status counts appear in public HTML or public
API responses. The browser receives private responses with `no-store`. Signing out goes through the
outpost's sign-out flow.

Atlas's collector, `collect.py`, reads Kuma's SQLite database in read-only mode. It selects only
monitor names, active flags, timing configuration, and heartbeat status/time/ping;
it never exports credentials, push tokens, URLs, heartbeat messages, or saved
responses. The API cannot open Kuma's database. It reads reduced snapshots only.
Existing Kuma monitor names map checks to cards; remaining checks appear under
Infrastructure privately. Kuma remains the alerting source for its own monitors.

Additional HTTP reachability checks cover the site, Element, Seerr, Uptime Kuma,
the movie-night console, Transmission, and T3 Code. Nook's local HTTPS hosts are reached
over Tailscale while verifying certificates against their original names.
Sunshine's TCP listener is checked on Nook, with a reduced status file served
only to Atlas over Tailscale. Its control panel remains LAN-only. Authenticated
HTTP responses and Transmission's expected 409 establish
reachability, not successful login or full user workflows. Check details label
the measurement type. Dashboard-only probes do not configure Kuma alerts.

Any failed component marks its card unavailable. Missing or stale heartbeats
become Unknown, retrying checks stay Retrying, and paused/maintenance states are
preserved. Push freshness follows the configured deadline, including day-long
backup jobs. Snapshots older than two minutes become Unknown. Browser refreshes
every 30 seconds and on returning to the tab. Failed session checks clear private
data from the current view.

## Rollout and troubleshooting

Follow the [release runbook](releases.md) for all host changes. Reporters
can safely arrive before the collector. For a dashboard-only rollout, bring
up Nook's collector first, then Atlas's dashboard, then remaining reporters
during their normal approved updates. Keep Asterion and Lyra inactive. No new DNS record,
secret, SSH session or updater opt-in is required for reporting.

Check `forge-report.timer` and the journal of `forge-report.service` on Linux,
or the `forge-report` launch daemon on Vega. If all rows are overdue, check
`forge-reports.service` on Nook and `home-dashboard-status.service` on Atlas.
Confirm the Tailscale addresses in the network inventory after re-enrollment.
Verify anonymous access shows only the two public services, then sign in and
compare each fresh revision with `/run/current-system/etc/forge/revision`.
Roll back the affected system using its normal recovery procedure. Older
reporters or collectors can disappear without blocking service checks or
deployments. Nook's history survives a collector restart.

Run the dashboard tests and configuration checks with Nix.

```sh
nix build --no-link .#checks.aarch64-darwin.home-dashboard .#checks.aarch64-darwin.fleet
```
