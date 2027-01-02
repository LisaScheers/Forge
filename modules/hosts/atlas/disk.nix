{
  flake.modules.nixos.atlas-local = {lib, ...}: {
    disko.devices = {
      disk = {
        disk1 = {
          type = "disk";
          device = lib.mkDefault "/dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_106359010";
          content = {
            type = "gpt";
            partitions = {
              boot = {
                name = "boot";
                size = "1M";
                type = "EF02";
                priority = 1;
              };
              esp = {
                name = "ESP";
                size = "500M";
                type = "EF00";
                content = {
                  type = "filesystem";
                  format = "vfat";
                  mountpoint = "/boot";
                };
              };
              root = {
                size = "100%";
                content = {
                  type = "filesystem";
                  format = "ext4";
                  mountpoint = "/";
                };
              };
            };
          };
        };
      };
    };
  };
}
