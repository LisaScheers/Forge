{
  den.aspects."lisa@asterion".homeManager = {pkgs, ...}: {
    home.packages = [pkgs.element-desktop];
  };
  den.aspects."lisa@vega".homeManager.programs.element-desktop = {
    enable = true;
  };
  # Its module manages web config.json, not the private Electron preferences.
  den.aspects."lisa@vega".homeManager.forge.mutablePreferences = {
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
