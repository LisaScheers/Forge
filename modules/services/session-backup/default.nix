{lib, ...}: let
  safePath = lib.types.strMatching "/[A-Za-z0-9._/-]+";
  user = "session-backup";
in {
  den.aspects.session-backup-server.nixos = {
    config,
    lib,
    pkgs,
    ...
  }: let
    cfg = config.services.sessionBackupServer;
  in {
    options.services.sessionBackupServer = {
      directory = lib.mkOption {
        type = safePath;
        description = "Directory holding the restic repository.";
      };
      authorizedKey = lib.mkOption {
        type = lib.types.singleLineStr;
        description = "Public key that may write the repository; it can only run the SFTP server.";
      };
    };
    config = {
      users.users.${user} = {
        isSystemUser = true;
        group = user;
        useDefaultShell = true;
        home = cfg.directory;
        openssh.authorizedKeys.keys = [''restrict,command="${pkgs.openssh}/libexec/sftp-server -d ${cfg.directory}" ${cfg.authorizedKey}''];
      };
      users.groups.${user} = {};
      systemd.tmpfiles.rules = ["d ${cfg.directory} 0700 ${user} ${user} - -"];
    };
  };
}
