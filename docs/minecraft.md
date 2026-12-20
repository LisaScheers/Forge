# Minecraft

Nook's Minecraft services use its Kingston SSD and are manual-only:

| Service | Pack | Directory under `/srv/disks/second-life-cache/minecraft` |
| --- | --- | --- |
| `atm10-8-0` | All the Mods 10 8.1 (original world) | `atm10-8.0` |
| `atm10-aero` | CutieCraft 0.8.0-cutiecraft.1 (ATM10: Aeronautics) | `cutiecraft-0.8.0` |
| `ftb-skies-2-aero` | FTB Skies 2: Aero 1.14.0 | `ftb-skies-2-aero-1.13.0` |
| `ftb-stoneblock-4` | FTB StoneBlock 4 1.26.0 | `ftb-stoneblock-4` |

FTB Skies 2: Aero first started at Lisa's request on 2026-10-20. The original
ATM10 Aero 0.7.1 installation was never started and remains on disk. Both Aero
packs use Minecraft 1.21.1 and Nix-provided Java 21,
with an 8–15 GiB heap and 20 GiB service memory limit. ATM10 Aero uses
NeoForge 21.1.250; FTB uses 21.1.262. Dedicated service users own each
installation. A `.prepared` marker gates startup. Neither unit is wanted by a boot target; starting one
stops the other because they share TCP 25565. RCON is disabled. Existing
operator identities were retained; no old world or extra mods were copied.

Do not start either Aero server until Lisa requests it. Start exactly one pack:

```sh
ssh nook sudo systemctl start ftb-stoneblock-4.service
# Previous packs:
ssh nook sudo systemctl start atm10-aero.service
ssh nook sudo systemctl start ftb-skies-2-aero.service
ssh nook sudo systemctl start atm10-8-0.service
```

FTB Skies 2: Aero generated its new world and reported ready at 14:40:17
Europe/Brussels on 2026-10-20. Direct Nook and `mc.bylisa.dev:25565` status
requests returned Minecraft 1.21.1, protocol 767; both ATM10 services were
stopped. Joining and island generation have not been tested.

## FTB StoneBlock 4 update, 2026-12-19

Updated FTB StoneBlock 4 from 1.25.0 to the latest official release,
[1.26.0](https://www.feed-the-beast.com/modpacks/130-ftb-stoneblock-4)
(pack `130`, version `100682`), using the official FTB Server Installer
`v1.0.54` (`serverinstall_130_100682`, SHA256
`4000f33360e101e86e5e6841898b6ff83a067317757283b7081e00b7f29135d5`) with
`-pack 130 -version 100682 -auto -no-java -accept-eula -validate` and Nix
Java 21 (`21.0.13.1`). Minecraft (`1.21.1`) and NeoForge (`21.1.268`) are
unchanged.

The service keeps its existing `ftb-stoneblock-4` installation path. The
updated installation was prepared in a staged copy and moved into place; no
whole-system NixOS activation was needed. The Nix service description is
updated for the next deployment; the currently loaded unit description still
says 1.25.0 while the installed `.manifest.json` records 1.26.0.

Zero players were online before stopping (`eliasbe` had disconnected at
16:31:40 CET). `world/level.dat` was saved on shutdown at 16:37:27 CET and all
processes were stopped before backup. The full archive passed GNU tar content
and metadata comparison; its SHA256
(`f5bb01ac9eadba75c8b0fa517ce7aff832dc3103287b64132ad81e03e5396872`) is
recorded beside it:

`/srv/disks/western-digital-hdd/minecraft/backups/ftb-stoneblock-4-before-1.26.0-2026-12-19/server-1.25.0.tar`

An additional untouched rollback installation remains on the SSD at
`ftb-stoneblock-4-before-update-2026-12-19`. Stop the service before restoring
either backup; never run both world copies.

The installer appended `-Xmx8192M` to `user_jvm_args.txt`; the previous
8–15 GiB heap settings (`-Xms8G -Xmx15G -XX:+UseG1GC
-XX:+UnlockDiagnosticVMOptions -XX:-UseBASE64Intrinsics`) were restored before
startup. Before startup, all 7,301 non-clientonly files in `.manifest.json`
were present and matched their expected SHA1 hashes (with all 31 quest reward
table files now lowercase, resolving `#14233`), and SHA256 comparison confirmed
all 610 files outside the pack manifest and generated launcher/library files
were unchanged, including the world, `ftbbackups3/`, server properties,
operators, and JVM arguments. The installer log and verification summary are
retained beside the archive.

`ftb-stoneblock-4.service` started at 16:39:25 CET and reported ready at
16:40:10 CET with zero restarts. Status pings to `mc.bylisa.dev:25565`,
`cutiecraft.bylisa.dev:25565`, and `100.106.233.104:25565` all returned
Minecraft 1.21.1, protocol 767, with zero players; `atm10-8-0`, `atm10-aero`,
and `ftb-skies-2-aero` remain stopped. A player join has not been tested;
clients must also update to FTB StoneBlock 4 1.26.0.

## FTB StoneBlock 4, 2026-12-12

Lisa requested replacing CutieCraft (`atm10-aero.service`) with FTB StoneBlock 4
[1.25.0](https://www.feed-the-beast.com/modpacks/130-ftb-stoneblock-4) (pack
`130`, version `100668`). Join at `mc.bylisa.dev:25565` (or
`cutiecraft.bylisa.dev:25565`).

The official FTB Server Installer `v1.0.54` (`serverinstall_130_100668`, SHA256
`4000f33360e101e86e5e6841898b6ff83a067317757283b7081e00b7f29135d5`) installed
the pack and NeoForge `21.1.268` into
`/srv/disks/second-life-cache/minecraft/ftb-stoneblock-4` with
`-auto -no-java -accept-eula -validate` using Nix Java 21 (`21.0.13.1`). All
7,279 non-clientonly files in `.manifest.json` matched their expected SHA1
hashes on disk.

`server.properties` uses the pack's `default-server.properties`
(`enable-command-block=true`, `allow-nether=false`, `allow-flight=true`,
`spawn-protection=512`, `difficulty=normal`, `level-type=minecraft\:normal`)
with online mode enabled and RCON disabled. `user_jvm_args.txt` sets
`-Xms8G -Xmx15G -XX:+UseG1GC` and retains the installer's
`-XX:+UnlockDiagnosticVMOptions -XX:-UseBASE64Intrinsics`. Existing operators
(`Lisa_S000`, `eliasbe`) were copied from `cutiecraft-0.8.0/ops.json`.

Nook was deployed with `just deploy nook`, which created the `ftb-stoneblock-4`
system user, group, and manual-only unit, updated mutual `Conflicts` across all
four pack units, and removed the obsolete Nov 8 `/etc/systemd/system.control/`
overrides. `atm10-aero.service` was stopped before installation; its
`cutiecraft-0.8.0` directory remains untouched on SSD.

`ftb-stoneblock-4.service` started at 22:35:42 CET and reported ready at
22:36:27 CET with zero restarts. Status pings to `mc.bylisa.dev:25565`,
`cutiecraft.bylisa.dev:25565`, and `100.106.233.104:25565` all returned
Minecraft 1.21.1, protocol 767, with zero players; `atm10-8-0`, `atm10-aero`,
and `ftb-skies-2-aero` remain stopped. A player join has not been tested.

## CutieCraft, 2026-11-08

Lisa requested replacing the current pack with her local CutieCraft instance,
a fresh world seeded with `CutieCraft`, and disabled spawn protection. Join at
`cutiecraft.bylisa.dev:25565`; `mc.bylisa.dev` reaches the same server.

The official ATM10: Aeronautics 0.8.0 server archive (CurseForge file 9366712)
provides the base. Local configuration, KubeJS, default configs and custom mods
were overlaid from the CutieCraft instance. All 431 server JARs match the
client's SHA256 hashes. Six client-only additions were omitted: Dark Mode
Everywhere, Drippy Loading Screen, Iris, Not Enough Animations, Sodium Extra,
and Sodium. The installed `cutiecraft-server-manifest.json` records exact hashes.
NeoForge remains 21.1.250 and uses the existing Nix Java 21 installation.

The fresh world's saved seed is `657777154`, Minecraft's numeric interpretation
of `CutieCraft`. `server.properties` sets `spawn-protection=0`, online mode,
disabled RCON, flight allowed, view distance 7 and simulation distance 4.
The previous FTB server's operators and existing Minecraft EULA acceptance were
retained. No previous world was copied or changed. The server reported ready at
22:47:24 CET with zero restarts.

Direct public IPv4 and IPv6 status requests returned Minecraft 1.21.1,
protocol 767, and the CutieCraft MOTD. An independent mcsrvstat.us request also
confirmed the IPv6 endpoint online. The seed was verified from the saved
world's `level.dat`, and spawn protection from the running server's properties.

Only the Nix-built Minecraft and Cloudflare DDNS units were activated; no
whole-system configuration or unrelated pending Forge edits were deployed.
NixOS's generated `/etc/systemd/system` directory is read-only, so the scoped
units are linked through `/etc/systemd/system.control`. The same links are
declared with `environment.etc` in the Minecraft module for future deployments.
Their closures are rooted at `/nix/var/nix/gcroots/cutiecraft/`. The servers
remain manual-only across boots, matching their previous policy.

Cloudflare DDNS now maintains DNS-only A and AAAA records for
`cutiecraft.bylisa.dev`, using the existing Minecraft TCP forwarding rules.
Simple Voice Chat listens on UDP 24454. That port is declared in Nix and was
opened in Nook's temporary firewall port set for this scoped activation;
external voice connectivity and a player join have not been tested.

The original FTB and ATM installations remain intact. Previous unit files and
their store paths are saved under:

`/srv/disks/western-digital-hdd/minecraft/backups/cutiecraft-before-2026-11-08/`

To roll back the scoped deployment, stop `atm10-aero.service`, remove its and
Cloudflare DDNS's two CutieCraft links from `/etc/systemd/system.control`, reload
systemd, then start the chosen previous service. The original ATM10 Aero 0.7.1
directory remains `atm10-aero-0.7.1`. Revert the Minecraft module before a later
whole-system deployment if retaining the rollback.

The targeted unit builds and systemd verification passed. At the time, the
broader `dendritic` check failed on the visualize skill's recipe; that recipe
has since moved to `packages/visualize-skill/` and the check passes.

## FTB update, 2026-10-28

Updated FTB Skies 2: Aero from 1.13.0 to the latest official release,
[1.14.0](https://www.feed-the-beast.com/modpacks/134-modpack/versions)
(pack `134`, version `100576`), using FTB Server Installer 1.0.53 and the
existing Nix Java 21. NeoForge updated from 21.1.250 to 21.1.262.

The service keeps its original `ftb-skies-2-aero-1.13.0` installation path.
The updated installation was prepared separately and moved into that path;
no whole-system NixOS activation was needed. The Nix service description is
updated for the next deployment; the currently loaded description still says
1.13.0. The installed `.manifest.json` records 1.14.0.

Zero players were online before stopping. The existing launcher's SIGINT
stop exited 130 without a final-save message; `world/level.dat` contained the
21:01:28 CET autosave. All processes were stopped before backup. The full
archive passed GNU tar content and metadata comparison; its SHA256 is recorded
beside it:

`/srv/disks/western-digital-hdd/minecraft/backups/ftb-skies-2-aero-before-1.14.0-2026-10-28/server-1.13.0.tar`

An additional untouched rollback installation remains on the SSD at
`ftb-skies-2-aero-1.13.0-before-update-2026-10-28`. Stop the service before
restoring either backup; never run both world copies.

Before startup, all 11,426 installed pack files were present and matched
the manifest except the retained Ultimine `exhaustion_per_block: 0.0d`
customization. SHA256 comparison also confirmed that all 446 files outside
the pack manifest and generated launcher/library files were unchanged,
including the world, player data, server settings and JVM heap settings.
The installer log and pack verification results are retained beside the archive.

Started at 21:07:19 CET and reported ready at 21:08:31 CET (Europe/Brussels).
Direct Nook and `mc.bylisa.dev:25565` status requests both returned Minecraft
1.21.1, protocol 767, with zero players; the service had zero restarts. The
running Java command uses NeoForge 21.1.262 in the existing installation path.
Both ATM10 services remain stopped. A player join has not been tested; clients
must also update to FTB Skies 2: Aero 1.14.0.

## Original ATM10 world recovery, 2026-10-20

Lisa chose to restore the original ATM10 8.1 world, rather than start an Aero
world. Recovery uses `atm10-8.1-current.tar` below, extracted with GNU tar's
`--acls --xattrs --numeric-owner` into the original SSD location. Compare the
restored tree against the archive before changing ownership to `atm10-8-0`.
Keep the retirement archive intact.

The full archive comparison passed. Minecraft reported ready at 12:51:41
Europe/Brussels; both direct Nook and `mc.bylisa.dev:25565` status requests
returned Minecraft 1.21.1, protocol 767, with zero players. Both Aero services
remained stopped.

The restored service launches the saved installation directly, preserving its
mods, settings, JVM arguments, operators, RCON configuration and ComputerCraft
programs. It requires `world/level.dat`, preventing accidental world creation.
It conflicts with both Aero services and uses Java 21 with the saved 8–15 GiB
heap and a 20 GiB service memory limit.

The recovery installs only the Nix-built service at runtime; no older whole
system configuration is activated. Its dependencies are retained by
`/nix/var/nix/gcroots/atm10-restored-service`. The declarative definition is in
`modules/services/minecraft/server.nix`. Until that definition is deployed,
the runtime unit disappears on reboot; it can be relinked with:

```sh
ssh nook sudo systemctl link --runtime /nix/var/nix/gcroots/atm10-restored-service/atm10-8-0.service
ssh nook sudo systemctl daemon-reload
ssh nook sudo systemctl start atm10-8-0.service
```

## ATM10 retirement, 2026-10-18

ATM10 8.1 (`atm10-8-0.service`) was shut down cleanly before backup. Its retired
service definitions and the unused ATM10 TTS, ATM10 6.6, ATM11, Cutie Craft,
CUS2 and All the Mons definitions were removed from Nook's module.

Backups are private to root on Nook's HDD:

`/srv/disks/western-digital-hdd/minecraft/backups/retirement-2026-10-18/`

- `atm10-8.1-current.tar`: full final SSD installation, including world,
  players, ComputerCraft programs, mods, configuration and local backups.
  GNU tar comparison against the stopped source verifies contents and
  metadata; `SHA256SUMS` records the archive checksum.
- `atm10-8-0.service.txt`: the former effective service definition.
- `rcon.password`: retired root-owned RCON credential; restore to the path
  in the old unit when recovering ATM10. Neither Aero server uses it.
- `stale-hdd-atm10-8.0/`: earlier HDD rollback installation, stale since the
  2026-10-02 SSD migration.
- `stale-var-atm10-8.0/`: earlier `/var/minecraft` rollback installation;
  world, mods and settings retained and checksum-compared. Generated BlueMap
  render cache omitted from this older copy.
- `atlas-retired-minecraft.tar.zst`: Atlas's entire retired `/var/minecraft`
  tree (ATM10 7.0, 7.2 and 8.0, All the Mons, Cutie Craft and old backups).
  Streamed directly to Nook. Source and archive manifests compare every file's
  SHA256, path, type, mode, numeric owner/group, mtime, symlink target and xattrs.
  Both manifests and the verification helper are saved under `staging/`.
  The original tree is removed only after comparison succeeds.
- `staging/`: original Aero ZIPs and installation logs.

The old SSD working directory is removed only after the final backup passes
comparison. The stale installations are preserved under the backup directory,
not used as active server roots. Restore the final archive when recovering
current play; the stale copies do not contain later progress.

To restore, keep both Aero services stopped, extract the archive into an
empty recovery directory with GNU tar (`--acls --xattrs --numeric-owner`),
and restore the old service configuration from Git history. Review ownership,
paths and credentials before starting. Do not start multiple world copies.

The Minecraft-only activation uses the exact deployed baseline, Forge
`579be0d`, plus `modules/services/minecraft/server.nix`, to avoid applying the
newer system dependencies in the current checkout. The same Minecraft module
is saved in the current checkout for future deployments.

## Installation sources

Original ZIPs remain in Lisa's Downloads directory:

- `ATM10AERO-0.7.1-server.zip`, SHA256
  `728195644be4c103057bf763b710c960cff4042b250971253aa9d9a8e031ccf0`.
  Its launcher supports `ATM10_INSTALL_ONLY=true`; this installs NeoForge
  without launching Minecraft.
- `ftb-skies-2-aero-1.13.0-server.zip`, SHA256
  `516244c86f85360f5bc46400dedaaee6477039fa9e202240990db84e1622ab06`.
  Contains download scripts only. Official FTB installer: pack `134`, version
  `100527`, `-auto -no-java`; downloads pack files and installs NeoForge using
  Java from a temporary Nix environment. The installer does not start Minecraft.

## Connection routing

The addresses are `cutiecraft.bylisa.dev:25565` and `mc.bylisa.dev:25565`.
Nook's Cloudflare DDNS updater
maintains DNS-only A and AAAA records. UniFi forwards WAN1 TCP 25565 to
`192.168.111.2:25565`; its `Minecraft ATM10 IPv6` firewall rule allows the same
port to `2a02:1810:515:c680:f22f:74ff:fe1d:7b9b`. Update that rule if the ISP
changes Nook's IPv6 prefix.

Atlas also forwards public TCP 25565 over Tailscale to
`100.106.233.104:25565`. It does not preserve client IP addresses; Minecraft
online-mode authentication stays enabled. Atlas's old ATM10 server remains
masked; its historical server files are archived on Nook's HDD.
