{
  flake.modules.nixos.nook-local = let
    commonMountOptions = [
      "defaults"
      "nofail"
      "x-systemd.device-timeout=5s"
    ];
    manualMountOptions = commonMountOptions ++ ["noauto"];
    dataDisk = device: mountpoint: {
      inherit device;
      type = "disk";
      content = {
        type = "gpt";
        partitions.data = {
          size = "100%";
          content = {
            type = "filesystem";
            format = "ext4";
            inherit mountpoint;
            mountOptions = manualMountOptions;
          };
        };
      };
    };
  in {
    disko.devices.disk = {
      system = {
        device = "/dev/disk/by-id/nvme-eui.002538ba71b63d8a";
        type = "disk";
        content = {
          type = "gpt";
          partitions = {
            MBR = {
              priority = 0;
              size = "1M";
              type = "EF02";
            };
            ESP = {
              priority = 1;
              size = "500M";
              type = "EF00";
              content = {
                type = "filesystem";
                format = "vfat";
                mountpoint = "/boot";
                mountOptions = ["umask=0077"];
              };
            };
            root = {
              priority = 2;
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
      "kingston-ssd" =
        dataDisk "/dev/disk/by-id/ata-KINGSTON_SUV400S37240G_50026B726406FC2C" "/srv/disks/second-life-cache";
      projects = {
        device = "/dev/disk/by-id/nvme-eui.00080d02000707ea";
        type = "disk";
        content = {
          type = "gpt";
          partitions.projects = {
            size = "100%";
            content = {
              type = "lvm_pv";
              vg = "projects";
            };
          };
        };
      };
      "western-digital-hdd" =
        dataDisk "/dev/disk/by-id/wwn-0x50014ee261c9005d" "/srv/disks/western-digital-hdd";
    };

    disko.devices.lvm_vg.projects = {
      type = "lvm_vg";
      # This Disko revision cannot declare VDO logical volumes. The migration
      # creates the PV, VG, and projects/data manually without running Disko's
      # full destroy graph.
      lvs = {};
    };

    fileSystems."/srv/disks/projects" = {
      device = "/dev/projects/data";
      fsType = "xfs";
      options = commonMountOptions ++ ["X-fstrim.notrim"];
    };

    # Add agent access without changing project ownership or granting wheel.
    # X adds traversal for directories and preserves executable-file access.
    systemd.tmpfiles.rules = [
      "a+ /srv/disks/projects - - - - u:codex:rwx,d:u:codex:rwx"
      "A+ /srv/disks/projects/projects - - - - u:codex:rwX,d:u:codex:rwx"
    ];
    # The disk uses nofail, so local-fs.target alone does not order this mount.
    systemd.services.systemd-tmpfiles-setup.after = ["srv-disks-projects.mount"];

    services.lvm.boot.vdo.enable = true;
  };
}
