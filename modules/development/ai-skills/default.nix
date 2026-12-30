_: {
  den.aspects.ai-environment.homeManager = {
    config,
    lib,
    pkgs,
    ...
  }: let
    cfg = config.forge.ai-skills;
    skillType = lib.types.either lib.types.lines lib.types.path;
    skillBuilder = pkgs.python3.withPackages (ps: [ps.pyyaml]);
    buildSkill = name: src:
      pkgs.runCommandLocal "skill-${name}" {nativeBuildInputs = [skillBuilder];} ''
        python3 -B ${./build_skill.py} ${lib.escapeShellArg name} ${src} "$out"
      '';
    # A bundled skill can be a single `<name>.md` file or a `<name>/` directory
    # (for skills with bundled references/scripts). Nix builds the `<name>/SKILL.md`
    # and `<name>/agents/openai.yaml` structure automatically when needed.
    bundledSkillSpecs = lib.concatLists (lib.mapAttrsToList (
        entry: type:
          if type == "regular" && lib.hasSuffix ".md" entry
          then let
            name = lib.removeSuffix ".md" entry;
          in [
            {
              inherit name;
              value = buildSkill name (./skills + "/${entry}");
            }
          ]
          else if type == "directory"
          then let
            src = ./skills + "/${entry}";
          in [
            {
              name = entry;
              value =
                if builtins.pathExists (src + "/agents/openai.yaml")
                then src
                else buildSkill entry src;
            }
          ]
          else []
      )
      (builtins.readDir ./skills));
    bundledSkillNames = map (spec: spec.name) bundledSkillSpecs;
    duplicateBundledSkills = lib.unique (builtins.filter (name: builtins.length (builtins.filter (other: other == name) bundledSkillNames) > 1) bundledSkillNames);
    bundledSkills = assert lib.assertMsg (duplicateBundledSkills == [])
    "Duplicate bundled skills in modules/development/ai-skills/skills (both <name>.md and <name>/ exist): ${lib.concatStringsSep ", " duplicateBundledSkills}";
      builtins.listToAttrs bundledSkillSpecs;
    effectiveSkills =
      lib.optionalAttrs cfg.enableBundledSkills bundledSkills
      // cfg.extraSkills;
    effectiveAgentSkills = effectiveSkills;
    effectiveAntigravitySkills = effectiveAgentSkills;
    effectiveCodexSkills = effectiveAgentSkills;
    effectiveClaudeSkills = effectiveAgentSkills;
  in {
    options.forge.ai-skills = {
      enable = (lib.mkEnableOption "the declarative ai skills environment") // {default = true;};

      agentsFile = lib.mkOption {
        type = lib.types.either lib.types.lines lib.types.path;
        default = ./AGENTS.md;
        defaultText = lib.literalExpression "./AGENTS.md";
        description = "Global instructions shared by Codex, Claude Code, Antigravity CLI and GitHub Copilot CLI.";
      };

      enableBundledSkills = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Whether to install the draft skills bundled with this module.";
      };

      extraSkills = lib.mkOption {
        type = lib.types.attrsOf skillType;
        default = {};
        description = "Additional shared skills keyed by their skill directory name.";
      };
    };

    config = lib.mkIf cfg.enable {
      home.packages = [pkgs.postplan-selfhosted];
      home.sessionVariables.POSTPLAN_API_URL = "https://plans.bylisa.dev";

      programs = {
        codex = {
          context = cfg.agentsFile;
          skills = effectiveCodexSkills;
        };

        claude-code = {
          context = cfg.agentsFile;
          skills = effectiveClaudeSkills;
        };

        antigravity-cli = {
          context.GEMINI = cfg.agentsFile;
          skills = effectiveAntigravitySkills;
        };

        github-copilot-cli = {
          context = cfg.agentsFile;
          skills = effectiveSkills;
        };
      };
    };
  };
}
