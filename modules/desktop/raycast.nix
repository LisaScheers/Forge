{
  # Raycast's updater daemon upgrades /Applications/Nix Apps/Raycast.app in
  # place, migrating main.db to a newer schema that the next `just switch`
  # breaks by restoring Nix's version. Raycast only honors
  # DisableAutomaticUpdates as a forced preference (`objectIsForcedForKey:`),
  # which macOS reads from /Library/Managed Preferences/.
  flake.modules.darwin.vega-local = {
    lib,
    pkgs,
    ...
  }: let
    managedPrefs = pkgs.writeText "com.raycast.macos.plist" (lib.generators.toPlist {escape = true;} {
      DisableAutomaticUpdates = true;
    });
  in {
    system.activationScripts.postActivation.text = ''
      echo "configuring Raycast managed preferences..." >&2
      install -d -m 0755 "/Library/Managed Preferences"
      install -m 0644 ${managedPrefs} "/Library/Managed Preferences/com.raycast.macos.plist"
    '';
  };

  flake.modules.homeManager.lisa-vega-local.targets.darwin.defaults."com.raycast.macos" = {
    raycastGlobalHotkey = "Command-49";
    raycastShouldFollowSystemAppearance = true;
    popToRootTimeout = 90;
    showFavoritesInCompactMode = true;
    keepWindowVisibleOnResignKey = false;
    RaycastDictationUseSystemDefaultInput = true;
    raycastPreferredWindowMode = "default";
    navigationCommandStyleIdentifierKey = "macos";
    quicklinks_enableAutoFillLink = false;
    raycastWindowPresentationMode = 0;
    mainWindowCaptureCopyToClipboard = true;
    raycastAlternativeEscape = false;
    raycastWindowEscapeKeyBehavior = 0;
    quicklinks_enableQuickSearch = false;
    showGettingStartedLink = true;
    mainWindowCaptureShowInFinder = false;
    mainWindowCaptureOpenQuickAccessOverlay = false;
    useHyperKeyIcon = false;
  };
}
