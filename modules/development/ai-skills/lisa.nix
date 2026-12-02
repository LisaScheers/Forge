{
  config,
  inputs,
  ...
}: {
  home.lisa = {pkgs, ...}: let
    modern-web-guidance = pkgs.callPackage ../../../packages/modern-web-guidance/package.nix {
      src = inputs.modern-web-guidance;
      inherit (import ../../../packages/tack-pin.nix "modern-web-guidance") version;
    };
  in {
    imports = [config.home.ai-environment];
    forge.ai-skills.enable = true;
    forge.ai-skills.extraSkills = {
      anatomy = "${inputs.anatomy}";
      ui-sdk = "${inputs.ui-sdk}/packages/core/skills/ui-sdk";
      chrome-extensions = "${modern-web-guidance}/share/skills/chrome-extensions";
      modern-web-guidance = "${modern-web-guidance}/share/skills/modern-web-guidance";
    };
  };
}
