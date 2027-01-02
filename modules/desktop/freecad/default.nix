{lib, ...}: {
  # Exported from FreeCAD's preferences; the app may rewrite user.cfg.
  flake.modules.homeManager.lisa-vega-local.forge.mutablePreferences."Library/Preferences/FreeCAD/v1-1/user.cfg" = {
    settings = lib.importJSON ./user.cfg.json;
    format = "freecad";
  };
}
