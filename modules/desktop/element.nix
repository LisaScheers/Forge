{
  flake.modules.homeManager.lisa-asterion-local = {pkgs, ...}: {
    home.packages = [pkgs.element-desktop];
  };
  flake.modules.homeManager.lisa-vega-local.programs.element-desktop = {
    enable = true;
  };
  # Its module manages web config.json, not the private Electron preferences.
  flake.modules.homeManager.lisa-vega-local.forge.mutablePreferences = {
    "Library/Application Support/Element/electron-config.json" = {
      settings = {
        warnBeforeExit = true;
        minimizeToTray = true;
        spellCheckerEnabled = true;
        autoHideMenuBar = true;
        disableHardwareAcceleration = false;
        enableContentProtection = false;
        openAtLoginMinimised = true;
        locale = [
          "en"
        ];
      };
    };
  };
}
