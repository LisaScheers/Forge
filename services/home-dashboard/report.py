"""Observe the running closure independently of builds and activation."""
import json
import os
from pathlib import Path
import re
import subprocess
import sys


def generation(current, profile):
    # deploy-rs can wrap the system. Never label a test switch with the
    # generation of a different (e.g. failed or staged) profile.
    try:
        link = os.readlink(profile)
        if current.samefile(profile) or (current / "bin/switch-to-configuration").samefile(profile / "bin/switch-to-configuration"):
            match = re.fullmatch(r"system-(\d+)-link", Path(link).name)
            if match:
                return int(match[1])
    except OSError:
        pass
    return None


def reboot_needed(current, booted):
    if not booted.is_dir():
        return None
    artifacts = ["kernel", "initrd", "kernel-modules"]
    return any((current / item).resolve() != (booted / item).resolve()
               for item in artifacts if (current / item).exists())


def mode():
    if sys.platform == "darwin":
        return "manual"
    if Path("/var/lib/postgresql/.forge-maintenance").exists():
        return "maintenance"
    if Path("/var/lib/forge/hold").exists() or Path("/run/forge-manual").exists():
        return "held"
    if os.environ.get("FORGE_COMIN"):
        if not Path("/var/lib/forge/enable-comin").exists():
            return "disabled"
        if subprocess.run(["comin-health"], timeout=14).returncode:
            return "failed"
        result = subprocess.run(["comin", "confirmation", "show"], capture_output=True, timeout=5)
        if result.returncode:
            return "unknown"
        if b"needed for deploying" in result.stdout + result.stderr:
            return "pending"
    elif os.environ.get("FORGE_TIMER"):
        if subprocess.run(["systemctl", "is-failed", "--quiet", "nix-auto-sync-update.service"], timeout=5).returncode == 0:
            return "failed"
        if subprocess.run(["systemctl", "is-active", "--quiet", "nix-auto-sync-update.timer"], timeout=5).returncode:
            return "disabled"
    else:
        return "manual"
    return "automatic"


def observe():
    current = Path("/run/current-system").resolve(strict=True)
    try:
        state = mode()
    except (OSError, subprocess.TimeoutExpired):
        state = "unknown"
    return {"revision": (current / "etc/forge/revision").read_text().strip(),
            "system": current.name.split("-", 1)[0],
            "generation": generation(current, Path("/nix/var/nix/profiles/system")),
            "reboot": reboot_needed(current, Path("/run/booted-system")),
            "state": state}


if __name__ == "__main__":
    print(json.dumps(observe()))
