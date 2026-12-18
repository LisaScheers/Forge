{
  lib,
  stdenv,
  python3,
  openssh,
  git,
  _1password-cli,
  makeWrapper,
}: let
  python = python3.withPackages (ps: [ps.cryptography]);
  isDarwin = stdenv.hostPlatform.isDarwin;
  touchIdBin =
    if isDarwin
    then "${placeholder "out"}/bin/ai-ssh-agent-touchid"
    else "";
in
  stdenv.mkDerivation {
    pname = "ai-ssh-agent";
    version = "0.1.0";
    src = ../../tools/ai-ssh-agent;

    nativeBuildInputs = [makeWrapper];
    nativeCheckInputs = [python openssh git];

    postPatch = ''
      substituteInPlace ai_ssh_agent.py \
        --replace-fail '@opBin@' '${lib.getExe _1password-cli}' \
        --replace-fail '@sshKeygenBin@' '${openssh}/bin/ssh-keygen' \
        --replace-fail '@touchIdBin@' '${touchIdBin}'
    '';

    buildPhase = ''
      runHook preBuild
      ${lib.optionalString isDarwin ''
        $CC -fobjc-arc -O2 -Wall -Wextra \
          -framework Foundation -framework LocalAuthentication \
          touchid_helper.m -o ai-ssh-agent-touchid
      ''}
      runHook postBuild
    '';

    doCheck = true;
    checkPhase = ''
      runHook preCheck
      ${python}/bin/python3 -B -m unittest discover -s tests -p 'test_*.py' -v
      runHook postCheck
    '';

    installPhase = ''
      runHook preInstall
      install -Dm644 ai_ssh_agent.py "$out/lib/ai-ssh-agent/ai_ssh_agent.py"
      ${lib.optionalString isDarwin ''
        install -Dm755 ai-ssh-agent-touchid "$out/bin/ai-ssh-agent-touchid"
      ''}
      makeWrapper ${python}/bin/python3 "$out/bin/ai-ssh-agent" \
        --add-flags -I \
        --add-flags "$out/lib/ai-ssh-agent/ai_ssh_agent.py" \
        --prefix PATH : ${lib.makeBinPath [openssh _1password-cli]}
      makeWrapper "$out/bin/ai-ssh-agent" "$out/bin/ai-ssh-agent-git-sign" \
        --add-flags "git-sign"
      runHook postInstall
    '';

    meta = {
      description = "Dedicated SSH auth agent for AI coding agents with Touch ID unlock and audit logs";
      mainProgram = "ai-ssh-agent";
      platforms = lib.platforms.unix;
    };
  }
