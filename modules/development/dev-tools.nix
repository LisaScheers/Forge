let
  tools = pkgs:
    with pkgs; [
      just
      alejandra
      nil
      ripgrep
      oxfmt
      oxlint
      tree
      pnpm
      nodejs_24
    ];
in {
  # Install once per user on personal machines, system-wide on Macs without a managed account.
  den.aspects.dev-tools = {
    homeManager = {pkgs, ...}: {home.packages = tools pkgs;};
    darwin = {pkgs, ...}: {environment.systemPackages = tools pkgs;};
  };
}
