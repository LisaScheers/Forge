{
  config,
  lib,
  ...
}: {
  den.schema.user.classes = lib.mkDefault ["homeManager"];
  den.schema.host.imports = [
    ({name, ...}: {
      options.deploy = {
        enable = lib.mkEnableOption "manual recovery through deploy-rs";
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
}
