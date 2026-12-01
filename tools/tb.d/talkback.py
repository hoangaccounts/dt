"""Change History: 2026-12-01 — Add device selection and TalkBack control."""
import argparse
import os
from pathlib import Path
import re
import shlex
import shutil
import subprocess
import sys
import tempfile


class ToolError(Exception):
    pass


def adb(*args):
    try:
        result = subprocess.run(
            ["adb", *args], capture_output=True, text=True, timeout=20
        )
    except subprocess.TimeoutExpired:
        raise ToolError("ADB timed out; check the selected device.")
    if result.returncode:
        raise ToolError(result.stderr.strip() or result.stdout.strip() or "ADB failed.")
    return result.stdout.strip()


def shell(serial, *args):
    # ADB forwards a command string to the remote shell; quote even empty values.
    return adb("-s", serial, "shell", " ".join(shlex.quote(a) for a in args))


def devices():
    found = {}
    for line in adb("devices", "-l").splitlines():
        fields = line.split()
        if len(fields) < 2 or fields[1] != "device":
            continue
        model = next((s[6:] for s in fields[2:] if s.startswith("model:")), fields[0])
        found[fields[0]] = model.replace("_", " ")
    return found


def select_device(found, saved, switch=False, requested=None):
    if not found:
        raise ToolError("No authorized Android devices. Connect or authorize ADB.")
    if requested:
        if requested not in found:
            raise ToolError("Requested device is not connected: " + requested)
        return requested
    if not switch and saved in found:
        return saved
    if len(found) == 1:
        return next(iter(found))
    choices = sorted(found, key=lambda s: (s.startswith("emulator-"), found[s], s))
    print("Choose Android device:", file=sys.stderr)
    for i, serial in enumerate(choices, 1):
        print(f"  {i}. {found[serial]} ({serial})", file=sys.stderr)
    while True:
        try:
            answer = input("Device number: ").strip()
        except EOFError:
            raise ToolError("No device selected. Run dt tb device SERIAL.")
        if answer.isascii() and answer.isdigit() and 1 <= int(answer) <= len(choices):
            return choices[int(answer) - 1]
        print("Choose a number from the list.", file=sys.stderr)


def remember(path, serial):
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(mode="w", dir=path.parent, delete=False) as f:
        temp = f.name
        f.write(serial + "\n")
    try:
        os.replace(temp, path)
    finally:
        if os.path.exists(temp):
            os.unlink(temp)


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
    parser.add_argument("action", choices=("on", "off", "status", "device"))
    parser.add_argument("serial", nargs="?")
    args = parser.parse_args()
    if args.serial and args.action != "device":
        parser.error("SERIAL is only supported with device.")
    if not shutil.which("adb"):
        raise ToolError("Install Android SDK Platform Tools and put adb on PATH.")
    path = Path.home() / ".dt" / "tb" / "device"
    saved = path.read_text().strip() if path.exists() else None
    found = devices()
    serial = select_device(found, saved, args.action == "device", args.serial)
    if serial != saved:
        remember(path, serial)
    if args.action == "device":
        print(f"Selected: {found[serial]} ({serial})")
    else:
        control(serial, args.action)


if __name__ == "__main__":
    try:
        main()
    except (ToolError, OSError, KeyboardInterrupt) as exc:
        print(f"tb: {exc or 'Cancelled.'}", file=sys.stderr)
        sys.exit(2)
