{
  config,
  inputs,
  lib,
  ...
}: let
  fleet = lib.concatMap lib.attrValues (lib.attrValues config.den.hosts);
  hosts = assert lib.assertMsg (lib.allUnique (map (host: host.name) fleet)) "Deploy targets need unique host names";
    lib.listToAttrs (map (host: lib.nameValuePair host.name host) (builtins.filter (host: host.active || host.deploy.enable) fleet));
  deployable = lib.filterAttrs (_: host: host.deploy.enable) hosts;
  configurationOf = name: lib.getAttrFromPath hosts.${name}.intoAttr config.flake;
  systemOf = name: hosts.${name}.system;
  toplevel = name:
    if hosts.${name}.class == "darwin"
    then ["system"]
    else ["config" "system" "build" "toplevel"];
  activate = name: inputs.deploy-rs.lib.${systemOf name}.activate.${hosts.${name}.class} (configurationOf name);
  deploy = assert lib.assertMsg (hosts.atlas.deploy.hostname == "atlas") "The Atlas timer guard uses the atlas SSH alias"; {
    autoRollback = true;
    magicRollback = true;
    activationTimeout = 600;
    confirmTimeout = 60;

    nodes =
      lib.mapAttrs (host: node:
        {
          inherit (node.deploy) hostname sshUser;
          profiles.system = {
            user = "root";
            path = activate host;
          };
        }
        // lib.optionalAttrs node.deploy.interactiveSudo {inherit (node.deploy) interactiveSudo;})
      deployable;
  };

  # Per-host closure and deploy-rs checks; scripts/deploy.sh builds them before
  # deploying. Inactive recovery targets require an explicit private build.
  hostChecks = host: let
    checks = inputs.deploy-rs.lib.${systemOf host}.deployChecks (deploy // {nodes = {${host} = deploy.nodes.${host};};});
  in
    {
      ${host} = lib.getAttrFromPath (toplevel host) (configurationOf host);
    }
    // lib.optionalAttrs hosts.${host}.deploy.enable {
      "deploy-schema-${host}" = checks.deploy-schema;
      "deploy-activate-${host}" = checks.deploy-activate;
    };
in {
  flake.deploy = deploy;

  flake.deploySystems = lib.mapAttrs (host: _: systemOf host) deployable;
  flake.checks = lib.mkMerge (lib.mapAttrsToList (host: _: {${systemOf host} = hostChecks host;}) hosts);
  ci.targets =
    lib.mapAttrsToList (host: _: {
      # For example nixosConfigurations."atlas".config.system.build.toplevel.
      target = lib.concatStringsSep "." ([(builtins.head hosts.${host}.intoAttr) ''"${host}"''] ++ (toplevel host));
      system = systemOf host;
      checks = builtins.attrNames (hostChecks host);
    })
    hosts;

  perSystem = {system, ...}: let
    deployPackage = inputs.deploy-rs.packages.${system}.deploy-rs.overrideAttrs (old: {
      postPatch =
        (old.postPatch or "")
        + ''
          # Lix removed the legacy nix-store --serve protocol used by ssh://.
          substituteInPlace src/push.rs \
            --replace-fail '"ssh://{}@{}"' '"ssh-ng://{}@{}"'
        '';
    });
  in {
    apps = lib.optionalAttrs (inputs.deploy-rs.packages ? ${system}) {
      deploy = {
        type = "app";
        program = lib.getExe deployPackage;
      };
    };
  };
}
