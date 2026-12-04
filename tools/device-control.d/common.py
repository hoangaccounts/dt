"""Change History:
2026-12-01 — Shared device discovery, selection and shell integration.
2026-12-04 — Share Android/iOS target discovery with font size and show taps.
"""
import json
import os
import shutil
from pathlib import Path
import re
import shlex
import subprocess
import sys
import tempfile


class ToolError(Exception):
    pass


def command(*args):
    try:
        result = subprocess.run(
            list(args), capture_output=True, text=True, timeout=20
        )
    except subprocess.TimeoutExpired:
        raise ToolError("Command timed out: " + args[0])
    if result.returncode:
        raise ToolError(result.stderr.strip() or result.stdout.strip() or "Command failed: " + args[0])
    return result.stdout.strip()


def adb(*args):
    return command("adb", *args)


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


def discover_targets():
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



def select_device(found, saved, switch=False, requested=None, tool="tb"):
    if not found:
        raise ToolError("No authorized Android devices. Connect or authorize ADB." if tool == "tb"
                        else "No connected Android devices or booted iOS simulators.")
    if requested:
        if requested not in found:
            raise ToolError("Requested device is not connected: " + requested)
        return requested
    if not switch and saved in found:
        return saved
    if len(found) == 1:
        return next(iter(found))
    choices = sorted(found, key=lambda s: (s.startswith("emulator-"), found[s], s))
    print("Choose Android device:" if tool == "tb" else "Choose device:", file=sys.stderr)
    for i, serial in enumerate(choices, 1):
        print(f"  {i}. {found[serial]} ({serial})", file=sys.stderr)
    while True:
        try:
            answer = input("Device number: ").strip()
        except EOFError:
            raise ToolError(f"No device selected. Run dt {tool} switch ID.")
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


def shell_rc_files():
    home = Path.home()
    return [home / name for name in (".zshrc", ".bashrc", ".bash_profile")]


def shell_integration(tool, action, yes, dry):
    start = f"# dt:{tool} start"
    end = f"# dt:{tool} end"
    block = (start + "\n" + f"if ! command -v {tool} >/dev/null 2>&1; then\n"
             + f'  {tool}() {{ command dt {tool} "$@"; }}\nfi\n' + end + "\n")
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
    for path in targets:
        # Keep original line endings and preserve existing file permissions/symlinks.
        original = path.read_bytes().decode("utf-8") if path.is_file() else ""
        pattern = re.compile(r"(?m)^" + re.escape(start) + r"\r?\n.*?^" +
                             re.escape(end) + r"(?:\r?\n|$)", re.S | re.M)
        matches = list(pattern.finditer(original))
        starts = len(re.findall(r"(?m)^" + re.escape(start) + r"\r?$", original))
        ends = len(re.findall(r"(?m)^" + re.escape(end) + r"\r?$", original))
        if starts != len(matches) or ends != len(matches) or len(matches) > 1:
            raise ToolError("Malformed dt " + tool + " markers in " + str(path) +
                            "; inspect manually before proceeding.")
        if action == "install":
            # Replace only our marked legacy block; never user-defined commands.
            outside = pattern.sub("", original)
            if re.search(rf"(?m)^\s*(?:alias\s+{tool}=|(?:function\s+)?{tool}\s*\(\s*\)|function\s+{tool}\b)", outside):
                raise ToolError("Existing " + tool + " shortcut in " + str(path) + "; not overwriting it.")
            if matches:
                updated = pattern.sub(lambda _: block, original)
            else:
                separator = "" if not original or original.endswith("\n") else "\n"
                updated = original + separator + block
            if updated != original:
                edits.append((path, updated))
        elif action == "uninstall" and matches:
            edits.append((path, pattern.sub("", original)))
    if not edits:
        print("Shell shortcut already " + ("installed." if action == "install" else "removed."))
        if action == "install":
            print("Activate in this terminal: source " + shlex.quote(str(active)))
        return
    message = ("Install" if action == "install" else "Remove") + f" dt-owned {tool} shortcuts in:\n"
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
        print(f"Then run: {tool} status")
        print("Existing user-defined commands are preserved.")
    else:
        print("Removed. Open a new terminal to clear the shell function.")
        print("Saved device selection has been preserved.")

