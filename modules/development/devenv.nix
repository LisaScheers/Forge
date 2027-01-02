{
  den.aspects.lisa.homeManager = {pkgs, ...}: {
    home.packages = [
      pkgs.devenv
    ];
  };
}
