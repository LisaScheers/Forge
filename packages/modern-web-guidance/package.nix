# Google Chrome's Modern Web Guidance skills (modern-web-guidance and
# chrome-extensions) with their search CLI. `src` is the unpacked npm release
# from the modern-web-guidance tack pin: only that release ships the CLI and
# its search index with the skill text. Its SKILL.md runs the CLI through
# `npx -y ...@latest`; this build points it at the store copy instead.
{
  lib,
  makeWrapper,
  nodejs,
  runCommand,
  src,
  version,
}:
runCommand "modern-web-guidance-${version}" {
  nativeBuildInputs = [makeWrapper];
  meta = {
    description = "Modern web platform guidance skills for coding agents";
    homepage = "https://developer.chrome.com/docs/modern-web-guidance";
    license = lib.licenses.asl20;
    mainProgram = "modern-web-guidance";
  };
} ''
  mkdir -p "$out/share"
  cp -R ${src}/skills ${src}/LICENSE ${src}/THIRD_PARTY_NOTICES "$out/share/"
  chmod -R u+w "$out/share"

  skill="$out/share/skills/modern-web-guidance"
  # The CLI sends usage telemetry to Google unless DISABLE_TELEMETRY is set.
  makeWrapper ${lib.getExe nodejs} "$out/bin/modern-web-guidance" \
    --add-flags "$skill/modern-web.mjs" \
    --set-default DISABLE_TELEMETRY 1

  substituteInPlace "$skill/SKILL.md" \
    --replace-fail 'npx -y modern-web-guidance@latest' "$out/bin/modern-web-guidance" \
    --replace-fail 'Run `modern-web-guidance` directly with `npx`' 'Run `modern-web-guidance`'
  # Drop the npx runner, network and offline advice; the store copy needs none.
  sed -i '/^## Using npx \/ pnpx$/,/^## Guidelines$/{/^## Guidelines$/!d}' "$skill/SKILL.md"
  if grep -n 'npx' "$skill/SKILL.md"; then
    echo "SKILL.md still mentions npx" >&2
    exit 1
  fi
''
