"""Change History: 2026-12-01 — Add cross-platform dark mode CLI."""
import argparse
import json
from pathlib import Path
import re
import shutil
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "device-control.d"))
from common import ToolError, command, shell, devices, select_device, remember, shell_integration


def discover():
    found = {}
    errors = []
    if shutil.which("adb"):
        try:
            for serial, model in devices().items():
                found["android:" + serial] = "Android | " + model
        except ToolError as exc:
            errors.append(str(exc))
    if shutil.which("xcrun"):
        try:
            data = json.loads(command("xcrun", "simctl", "list", "devices", "booted", "-j"))
            for runtime, group in data["devices"].items():
                if not runtime.startswith("com.apple.CoreSimulator.SimRuntime.iOS-"):
                    continue
                for device in group:
                    if device["state"] == "Booted" and device.get("isAvailable", True):
                        found["ios:" + device["udid"]] = "iOS simulator | " + device["name"]
        except (ToolError, ValueError, KeyError, TypeError) as exc:
            errors.append(str(exc))
    if errors:
        if not found:
            raise ToolError("; ".join(errors))
        print("Warning: incomplete discovery: " + "; ".join(errors), file=sys.stderr)
    return found


def read_mode(target):
    platform, identifier = target.split(":", 1)
    if platform == "android":
        raw = shell(identifier, "cmd", "uimode", "night")
        match = re.fullmatch(r"Night mode:\s*(yes|no|auto|custom(?:_schedule|_bedtime)?)", raw)
        if match:
            value = match.group(1)
            return {"yes": "ON", "no": "OFF"}.get(value, value.upper())
    else:
        raw = command("xcrun", "simctl", "ui", identifier, "appearance")
        if raw in ("dark", "light"):
            return {"dark": "ON", "light": "OFF"}[raw]
    raise ToolError("Unexpected dark mode status: " + raw)


def control(target, action):
    platform, identifier = target.split(":", 1)
    if action != "status":
        desired = action.upper()
        if read_mode(target) != desired:
            if platform == "android":
                shell(identifier, "cmd", "uimode", "night", "yes" if action == "on" else "no")
            else:
                command("xcrun", "simctl", "ui", identifier, "appearance",
                        "dark" if action == "on" else "light")
        actual = read_mode(target)
        if actual != desired:
            raise ToolError("Dark mode change could not be verified: " + actual)
    else:
        actual = read_mode(target)
    print(f"Dark mode {actual} (configured) | {platform} | {identifier}")


def main():
    parser = argparse.ArgumentParser(prog="dt dm")
    parser.add_argument("action", choices=("on", "off", "status", "switch", "install", "uninstall"))
    parser.add_argument("identifier", nargs="?")
    parser.add_argument("--yes", action="store_true")
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()
    if args.action in ("install", "uninstall"):
        if args.identifier:
            parser.error("Unexpected ID for shell integration.")
        shell_integration("dm", args.action, args.yes, args.dry_run)
        return
    if args.yes or args.dry_run:
        parser.error("--yes and --dry-run apply to install/uninstall only.")
    if args.identifier and args.action != "switch":
        parser.error("ID is only supported with switch.")
    if not shutil.which("adb") and not shutil.which("xcrun"):
        raise ToolError("Install Android SDK Platform Tools or Xcode.")
    path = Path.home() / ".dt" / "dm" / "device"
    saved = path.read_text().strip() if path.exists() else None
    found = discover()
    requested = args.identifier
    if requested and requested not in found:
        matches = [target for target in found if target.split(":", 1)[1] == requested]
        if len(matches) == 1:
            requested = matches[0]
    target = select_device(found, saved, args.action == "switch", requested, tool="dm")
    if target != saved:
        remember(path, target)
    if args.action == "switch":
        print(f"Selected: {found[target]} ({target})")
    else:
        control(target, args.action)


if __name__ == "__main__":
    try:
        main()
    except (ToolError, OSError, KeyboardInterrupt) as exc:
        print(f"dm: {exc or 'Cancelled.'}", file=sys.stderr)
        sys.exit(2)
