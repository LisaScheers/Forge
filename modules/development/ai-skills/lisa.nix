{
  config,
  inputs,
  ...
}: {
  home.lisa = {
    imports = [config.home.ai-environment];
    forge.ai-skills.enable = true;
    forge.ai-skills.extraSkills = {
      anatomy = "${inputs.anatomy}";
      ui-sdk = "${inputs.ui-sdk}/packages/core/skills/ui-sdk";
    };
  };
}
