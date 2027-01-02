{
  config,
  inputs,
  ...
}: {
  den.aspects.lisa.includes = [config.den.aspects.ai-environment];
  den.aspects.lisa.homeManager = {pkgs, ...}: let
    modern-web-guidance = pkgs.callPackage ../../../packages/modern-web-guidance/package.nix {
      src = inputs.modern-web-guidance;
      inherit (import ../../../packages/tack-pin.nix "modern-web-guidance") version;
    };
  in {
    forge.ai-skills.enable = true;
    forge.ai-skills.extraSkills = {
      ui-sdk = "${inputs.ui-sdk}/packages/core/skills/ui-sdk";
      modern-web-guidance = "${modern-web-guidance}/share/skills/modern-web-guidance";
    };
  };
}
