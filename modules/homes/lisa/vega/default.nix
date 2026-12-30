{config, ...}: {
  den.aspects."lisa@vega".includes = [config.den.aspects.workstation];
  den.aspects."lisa@vega".homeManager.manual.manpages.enable = false;
}
