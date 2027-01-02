{inputs, ...}: {
  imports = [inputs.den.flakeModule];
  den.systems = import inputs.systems;
}
