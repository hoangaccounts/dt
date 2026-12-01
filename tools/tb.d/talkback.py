"""Change History: 2026-12-01 — Add device selection and TalkBack control.
2026-12-01 — Add reversible Bash/Zsh shortcut integration.
"""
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


MARKER_START = "# dt:tb start"
MARKER_END = "# dt:tb end"
SHELL_BLOCK = (
    MARKER_START + "\n"
    'if ! command -v tb >/dev/null 2>&1; then\n'
    '  tb() { command dt tb "$@"; }\n'
    'fi\n' + MARKER_END + "\n"
)


def shell_rc_files():
    home = Path.home()
    return [home / name for name in (".zshrc", ".bashrc", ".bash_profile")]


def shell_integration(action, yes, dry):
    files = shell_rc_files()
    if action == "install":
        targets = [p for p in files if p.is_file()]
        # Match jump-dir's existing-rc convention, and ensure the active shell
        # gets its own rc even if only another shell's rc currently exists.
        active = files[0] if Path(os.environ.get("SHELL", "bash")).name == "zsh" else files[1]
        if active not in targets:
            targets.append(active)
    else:
        targets = [p for p in files if p.is_file()]
    edits = []
    installed = []
    for path in targets:
        # Keep original line endings and preserve existing file permissions/symlinks.
        original = path.read_bytes().decode("utf-8") if path.is_file() else ""
        pattern = re.compile(r"(?m)^" + re.escape(MARKER_START) + r"\r?\n.*?^" +
                             re.escape(MARKER_END) + r"(?:\r?\n|$)", re.S | re.M)
        matches = list(pattern.finditer(original))
        starts = len(re.findall(r"(?m)^" + re.escape(MARKER_START) + r"\r?$", original))
        ends = len(re.findall(r"(?m)^" + re.escape(MARKER_END) + r"\r?$", original))
        if starts != len(matches) or ends != len(matches) or len(matches) > 1:
            raise ToolError("Malformed dt tb markers in " + str(path) +
                            "; inspect manually before proceeding.")
        if matches and "tb() " in matches[0].group():
            installed.append(path)
        if action == "install":
            # Replace only our marked legacy block; never user-defined commands.
            outside = pattern.sub("", original)
            if re.search(r"(?m)^\s*(?:alias\s+tb=|(?:function\s+)?tb\s*\(\s*\)|function\s+tb\b)", outside):
                raise ToolError("Existing tb shortcut in " + str(path) + "; not overwriting it.")
            if matches:
                updated = pattern.sub(lambda _: SHELL_BLOCK, original)
            else:
                separator = "" if not original or original.endswith("\n") else "\n"
                updated = original + separator + SHELL_BLOCK
            if updated != original:
                edits.append((path, updated))
        elif action == "uninstall" and matches:
            edits.append((path, pattern.sub("", original)))
    if action == "status":
        print("Installed: " + ("yes" if installed else "no"))
        for path in installed:
            print(path)
        return
    if not edits:
        print("Shell shortcut already " + ("installed." if action == "install" else "removed."))
        if action == "install":
            print("Activate in this terminal: source " + shlex.quote(str(active)))
        return
    message = ("Install" if action == "install" else "Remove") + " dt-owned tb shortcuts in:\n"
    message += "\n".join("  " + str(path) for path, _ in edits)
    if dry:
        print(message)
        return
    if not yes:
        print(message)
        try:
            answer = input("Continue? [y/N] ").strip().lower()
        except EOFError:
            answer = ""
        if answer not in ("y", "yes"):
            print("Canceled.")
            return
    for path, contents in edits:
        path.write_bytes(contents.encode("utf-8"))
    if action == "install":
        print("Installed. Run the following in your current terminal (or open a new one):")
        print("  source " + shlex.quote(str(active)))
        print("Then run: tb on; tb off")
        print("Existing user-defined commands are preserved.")
    else:
        print("Removed. Open a new terminal to clear the shell function.")
        print("Saved device selection has been preserved.")


def main():
    parser = argparse.ArgumentParser(prog="dt tb")
    parser.add_argument("action", choices=("on", "off", "status", "device", "install", "uninstall"))
    parser.add_argument("serial", nargs="?")
    parser.add_argument("--yes", action="store_true")
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()
    if args.action in ("install", "uninstall"):
        if args.serial:
            parser.error("Unexpected SERIAL for shell integration.")
        shell_integration(args.action, args.yes, args.dry_run)
        return
    if args.yes or args.dry_run:
        parser.error("--yes and --dry-run apply to install/uninstall only.")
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
