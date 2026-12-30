{inputs, ...}: {
  # Codeberg Git fetches time out on cold runners. Use the same pinned
  # trees via commit archives, including nvim-dap's indirect consumers.
  overlays.nvim-codeberg = final: prev: {
    vimPlugins = prev.vimPlugins.extend (_: plugins:
      final.lib.genAttrs ["nvim-lint" "nvim-dap" "nvim-dap-python"] (name:
        plugins.${name}.overrideAttrs (old: {
          src = final.fetchzip {
            inherit (old.src) name;
            url = "${final.lib.removeSuffix "/" old.src.url}/archive/${old.src.rev}.tar.gz";
            hash = old.src.outputHash;
          };
        })));
  };

  perSystem = {
    system,
    pkgs,
    ...
  }: let
    editor = import ../../packages/nixvim/package.nix {
      inherit pkgs system;
      inherit (inputs) nixvim;
      inherit (pkgs) nixd;
      nixdSettings = inputs.self.lib.nixdSettings pkgs;
      inherit (pkgs) oxfmt oxlint;
      dotnetSdk = pkgs.dotnetCorePackages.sdk_10_0;
      inherit (pkgs) roslyn-ls csharpier netcoredbg;
    };
  in {
    packages.nixvim = editor;
    checks.nixvim = editor.config.build.test;
    checks.nixvim-tutorial = pkgs.runCommand "nixvim-tutorial-check" {} ''
      export HOME="$TMPDIR/home"
      export XDG_CONFIG_HOME="$HOME/.config"
      export XDG_DATA_HOME="$HOME/.local/share"
      export XDG_STATE_HOME="$HOME/.local/state"
      export XDG_CACHE_HOME="$HOME/.cache"
      mkdir -p "$HOME"
      ${editor}/bin/nvim --headless '+luafile ${../../packages/nixvim/tests/tutorial.lua}' > tutorial.log 2>&1 || {
        cat tutorial.log
        exit 1
      }
      cat tutorial.log
      touch "$out"
    '';
  };

  den.aspects.lisa.homeManager = {pkgs, ...}: {
    home.packages = [inputs.self.packages.${pkgs.stdenv.hostPlatform.system}.nixvim];
  };
}
