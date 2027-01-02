{
  m1n1,
  buildPackages,
  source,
}: let
  pin = import ../tack-pin.nix "asterion-m1n1";
  revision = pin.rev;
  version = "unstable-${pin.date}";
in
  (m1n1.override {customLogo = null;}).overrideAttrs (old: {
    pname = "asterion-gpu-m1n1";
    inherit version;
    M1N1_VERSION_TAG = "asterion-gpu-${builtins.substring 0 12 revision}";
    src = source;
    cargoDeps = m1n1.rustPlatform.fetchCargoVendor {
      pname = "asterion-gpu-m1n1";
      inherit version;
      src = "${source}/rust";
      sourceRoot = "rust";
      hash = "sha256-Rw9xhDAZx1YIiS62fKmSoq8FDZ1JJNhA7p/Wx35R7RQ=";
    };
    nativeCheckInputs =
      (old.nativeCheckInputs or [])
      ++ [
        buildPackages.git
        buildPackages.llvmPackages.clang
      ];
    preCheck =
      (old.preCheck or "")
      + ''
        # Host fixtures use both clang and cc. Keep Nix's production hardening
        # flags out of their deliberately synthetic C programs.
        mkdir check-bin
        # These fixtures compile excerpts that set globals without their
        # readers. Clang 23 rejects them under -Werror,-Wunused-but-set-global.
        # Use Clang 22 for the host cc fixtures only, retaining -Werror.
        ln -s ${buildPackages.llvmPackages_22.clang}/bin/clang check-bin/cc
        export PATH="$PWD/check-bin:$PATH"
        export NIX_HARDENING_ENABLE=
        git init -q
        git add .
        git -c user.name=Builder -c user.email=builder@example.invalid \
          -c commit.gpgsign=false commit -qm 'Pinned source validation fixture'
      '';
    passthru =
      (old.passthru or {})
      // {
        sourceRevision = revision;
        # This exposes the matching proxy client without installing anything on the Mac.
        proxySource = "${source}/proxyclient";
      };
    meta =
      old.meta
      // {
        description = "Pinned Asterion m1n1 bootloader and matching proxy sources";
        changelog = "https://github.com/omacom/m1n1/commit/${revision}";
      };
  })
