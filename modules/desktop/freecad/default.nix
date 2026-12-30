{lib, ...}: {
  # Exported from FreeCAD's preferences; the app may rewrite user.cfg.
  den.aspects."lisa@vega".homeManager.forge.mutablePreferences."Library/Preferences/FreeCAD/v1-1/user.cfg" = {
    settings = lib.importJSON ./user.cfg.json;
    format = "freecad";
  };
}
