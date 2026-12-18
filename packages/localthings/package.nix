{
  lib,
  buildHomeAssistantComponent,
  cbor2,
  smartthings-local,
  source,
}: let
  pin = import ../tack-pin.nix "localthings";
in
  buildHomeAssistantComponent {
    owner = "mbillow";
    domain = "localthings";
    inherit (pin) version;
    src = source;

    dependencies = [
      cbor2
      smartthings-local
    ];

    meta = {
      description = "Local OCF/CoAP-DTLS Home Assistant integration for Samsung appliances";
      homepage = "https://github.com/mbillow/localthings";
      license = lib.licenses.mit;
    };
  }
