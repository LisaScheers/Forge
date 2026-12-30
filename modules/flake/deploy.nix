{
  config,
  inputs,
  lib,
  ...
}: let
  fleet = lib.concatMap lib.attrValues (lib.attrValues config.den.hosts);
  hosts = assert lib.assertMsg (lib.allUnique (map (host: host.name) fleet)) "Deploy targets need unique host names";
    lib.listToAttrs (map (host: lib.nameValuePair host.name host) fleet);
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
      hosts;
  };

  # Per-host closure and deploy-rs checks; scripts/deploy.sh builds them before
  # deploying, and the host's CI job builds them together.
  hostChecks = host: let
    checks = inputs.deploy-rs.lib.${systemOf host}.deployChecks (deploy // {nodes = {${host} = deploy.nodes.${host};};});
  in {
    ${host} = lib.getAttrFromPath (toplevel host) (configurationOf host);
    "deploy-schema-${host}" = checks.deploy-schema;
    "deploy-activate-${host}" = checks.deploy-activate;
  };
in {
  den.schema.host.imports = [
    ({name, ...}: {
      options.deploy = {
        hostname = lib.mkOption {
          type = lib.types.str;
          default = name;
        };
        sshUser = lib.mkOption {
          type = lib.types.str;
          default = config.network.${name}.ssh.user;
          defaultText = lib.literalExpression "config.network.<host>.ssh.user";
        };
        interactiveSudo = lib.mkEnableOption "prompting for sudo during activation";
      };
    })
  ];
  flake.deploy = deploy;

  flake.deploySystems = lib.mapAttrs (host: _: systemOf host) hosts;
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
