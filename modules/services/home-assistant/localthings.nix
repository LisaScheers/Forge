{inputs, ...}: {
  overlays.localthings = final: prev: let
    haPythonPackages = prev.home-assistant.python3Packages;
    smartthings-local = haPythonPackages.callPackage ../../../packages/smartthings-local/package.nix {
      inherit (final) tzdata;
      source = inputs.smartthings-local;
    };
  in {
    home-assistant-custom-components =
      prev.home-assistant-custom-components
      // {
        localthings = haPythonPackages.callPackage ../../../packages/localthings/package.nix {
          inherit (final) buildHomeAssistantComponent;
          inherit smartthings-local;
          source = inputs.localthings;
        };
      };
  };

  flake.modules.nixos.nook-local = {
    lib,
    pkgs,
    ...
  }: {
    services.home-assistant.customComponents = [
      pkgs.home-assistant-custom-components.localthings
    ];
    # smartthings-local uses pyOpenSSL/cffi ffi.callback() for DTLS handshakes,
    # which requires writable+executable memory denied by NixOS's default HA unit.
    systemd.services.home-assistant.serviceConfig.MemoryDenyWriteExecute = lib.mkForce false;
  };
}
