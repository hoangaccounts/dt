"""Change History: 2026-12-01 — Add device selection and TalkBack control.
2026-12-01 — Add reversible Bash/Zsh shortcut integration.
2026-12-01 — Use switch instead of device; share device-control helpers.
"""
import argparse
from pathlib import Path
import re
import shutil
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "device-control.d"))
from common import ToolError, shell, devices, select_device, remember, shell_integration


COMPONENT = re.compile(r"[A-Za-z0-9_.$]+/[A-Za-z0-9_.$]+")
PACKAGES = {
    "com.google.android.marvin.talkback",
    "com.android.talkback",
    "com.samsung.android.accessibility.talkback",
}


def canonical(component):
    package, name = component.split("/", 1)
    return package + "/" + (package + name if name.startswith(".") else name)


def is_talkback(component):
    if not COMPONENT.fullmatch(component):
        return False
    package, name = canonical(component).split("/", 1)
    return package in PACKAGES and name.rsplit(".", 1)[-1] == "TalkBackService"


def read_services(serial, user):
    raw = shell(serial, "settings", "--user", user, "get", "secure",
                "enabled_accessibility_services")
    if raw in ("", "null"):
        return []
    parts = raw.split(":")
    if any(not COMPONENT.fullmatch(part) for part in parts if part):
        raise ToolError("Unexpected accessibility settings; refusing to overwrite them.")
    return [part for part in parts if part]


def installed_talkback(serial, user):
    result = shell(serial, "cmd", "package", "query-services", "--user", user,
                   "--components", "-a", "android.accessibilityservice.AccessibilityService")
    return sorted({canonical(line.strip()) for line in result.splitlines()
                   if is_talkback(line.strip())})


def control(serial, action):
    user = shell(serial, "am", "get-current-user")
    if not re.fullmatch(r"[0-9]+", user):
        raise ToolError("Could not determine the active Android user.")
    original = read_services(serial, user)
    active = [part for part in original if is_talkback(part)]
    if action == "status":
        if not active and not installed_talkback(serial, user):
            raise ToolError("TalkBack is not installed or discoverable on this device.")
        print(f"TalkBack {'ON' if active else 'OFF'} | {serial} | user {user}")
        return
    if action == "on":
        if active:
            desired = original
        else:
            candidates = installed_talkback(serial, user)
            if len(candidates) != 1:
                raise ToolError("No unique installed TalkBack service; no settings changed."
                                + (" Candidates: " + ", ".join(candidates) if candidates else ""))
            desired = original + candidates
    else:
        desired = [part for part in original if not is_talkback(part)]
    if desired != original:
        if read_services(serial, user) != original:
            raise ToolError("Accessibility settings changed concurrently; retry.")
        shell(serial, "settings", "--user", user, "put", "secure",
              "enabled_accessibility_services", ":".join(desired))
    actual = read_services(serial, user)
    if {canonical(x) for x in actual} != {canonical(x) for x in desired}:
        raise ToolError("Accessibility setting could not be verified; check device settings.")
    # Android's AccessibilityManager derives the global accessibility_enabled flag.
    # Never write it: other accessibility features may still be in use.
    print(f"TalkBack {'ON' if action == 'on' else 'OFF'} | {serial} | user {user}")


def main():
    parser = argparse.ArgumentParser(prog="dt tb")
    parser.add_argument("action", choices=("on", "off", "status", "switch", "install", "uninstall"))
    parser.add_argument("serial", nargs="?")
    parser.add_argument("--yes", action="store_true")
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()
    if args.action in ("install", "uninstall"):
        if args.serial:
            parser.error("Unexpected SERIAL for shell integration.")
        shell_integration("tb", args.action, args.yes, args.dry_run)
        return
    if args.yes or args.dry_run:
        parser.error("--yes and --dry-run apply to install/uninstall only.")
    if args.serial and args.action != "switch":
        parser.error("SERIAL is only supported with switch.")
    if not shutil.which("adb"):
        raise ToolError("Install Android SDK Platform Tools and put adb on PATH.")
    path = Path.home() / ".dt" / "tb" / "device"
    saved = path.read_text().strip() if path.exists() else None
    found = devices()
    serial = select_device(found, saved, args.action == "switch", args.serial)
    if serial != saved:
        remember(path, serial)
    if args.action == "switch":
        print(f"Selected: {found[serial]} ({serial})")
    else:
        control(serial, args.action)


if __name__ == "__main__":
    try:
        main()
    except (ToolError, OSError, KeyboardInterrupt) as exc:
        print(f"tb: {exc or 'Cancelled.'}", file=sys.stderr)
        sys.exit(2)
