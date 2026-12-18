{
  lib,
  buildPythonPackage,
  hatchling,
  hatch-vcs,
  cbor2,
  cryptography,
  pyopenssl,
  pytestCheckHook,
  tzdata,
  source,
}: let
  pin = import ../tack-pin.nix "smartthings-local";
in
  buildPythonPackage {
    pname = "smartthings-local";
    inherit (pin) version;
    pyproject = true;
    src = source;

    env.SETUPTOOLS_SCM_PRETEND_VERSION = pin.version;

    build-system = [
      hatchling
      hatch-vcs
    ];

    dependencies = [
      cbor2
      cryptography
      pyopenssl
    ];

    nativeCheckInputs = [
      pytestCheckHook
    ];

    preCheck = ''
      export TZDIR="${tzdata}/share/zoneinfo"
    '';

    # Sandbox lacks git (for repo pre-commit checks) and scrubs PYTHONPATH in
    # the subprocess import-isolation test.
    disabledTestPaths = [
      "tests/test_import_isolation.py"
      "tests/test_share_safety.py"
    ];

    pythonImportsCheck = [
      "smartthings_local"
    ];

    meta = {
      description = "Local CoAP-over-DTLS (OCF) transport and polling library for Samsung SmartThings appliances";
      homepage = "https://github.com/QuiteYellow/SmartThings-Local";
      license = lib.licenses.mit;
    };
  }
