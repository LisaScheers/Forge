# Cognee's state, archived on Nook every night and encrypted to Lisa's age key.
# The archive stays on Nook; no other host receives a copy.
{config, ...}: let
  pubkeys = config.secrets.pubkeys;
in {
  flake.modules.nixos.nook-local = {
    services.cogneeBackup = {
      storageRoot = "/srv/disks/projects/cognee";
      # The state docs/cognee.md lists; caches and images are re-created.
      paths = ["system" "data" "credentials" "openai" "mcp"];
      stopUnits = ["podman-cognee-mcp.service" "podman-cognee.service"];
      recipient = pubkeys.users.lisa;
      destination = "/srv/disks/projects/cognee-backup";
    };
  };
}
