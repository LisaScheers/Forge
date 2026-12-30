{
  den.aspects.lisa.homeManager = {pkgs, ...}: let
    inherit (pkgs.stdenv.hostPlatform) isDarwin;
  in {
    home.homeDirectory =
      if isDarwin
      then "/Users/lisa"
      else "/home/lisa";
    home.username = "lisa";
  };
}
