{config, ...}: let
  inherit (config.network) atlas;
  hostKeys = config.secrets.pubkeys.hosts;
in {
  flake.modules.nixos.nook-local = {config, ...}: {
    age.secrets.atlas-backup-pull-key.file = ../../security/agenix/secrets/nook/atlas-backup-pull-key.age;
    services.postgresqlBackupPull = {
      host = atlas.tailscale;
      hostKey = hostKeys.atlas;
      keyFile = config.age.secrets.atlas-backup-pull-key.path;
      destination = "/srv/disks/western-digital-hdd/backups/atlas-postgresql";
    };
  };
}
