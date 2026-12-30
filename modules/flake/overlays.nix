{lib, ...}: {
  options.overlays = lib.mkOption {
    type = lib.types.lazyAttrsOf lib.types.raw;
    default = {};
    description = "Package overlays owned by their features.";
  };
}
