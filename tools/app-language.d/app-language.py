#!/usr/bin/env python3
"""App language testing CLI.
Change History: 2026-1130 — Remove per-language confirmation; verify locale after completed Android launch.
Change History: 2026-11-29 — Add iOS launch and Android app-locale adapters.
2026-11-29 — Rename configure to config and add guided project setup.
2026-11-29 — Select physical devices first and discover installed application IDs.
2026-11-29 — Add reversible Bash/Zsh al shell shortcut.
2026-11-29 — Add numbered interactive language selection via switch.
2026-11-29 — Replace generic argparse help with explicit command usage.
2026-11-29 — Global active target, project profiles and automatic first-use setup.
2026-11-29 — Show saved active configuration in status without device discovery.
2026-11-29 — Discover app-specific languages and label fallback metadata.
2026-11-29 — Display device names and last successful language per app/device.
2026-11-29 — Include physical/simulator/emulator classification in status.
2026-11-29 — Eliminate device discovery from cached switches and default status; explicit metadata refresh.
2026-11-29 — Replace al with alang/aloc, share target configuration and preserve independent iOS launch overrides.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shlex
import subprocess
import sys
import tempfile
import plistlib
import xml.etree.ElementTree as ET

LANGUAGES = dict(bg="Bulgarian", cy="Welsh", de="German", el="Greek",
                 en="English", es="Spanish", et="Estonian", fi="Finnish",
                 fr="French", ga="Irish", hr="Croatian", it="Italian",
                 lb="Luxembourgish", lt="Lithuanian", lv="Latvian",
                 mt="Maltese", nl="Dutch", pt="Portuguese", sk="Slovak",
                 sl="Slovenian", sv="Swedish")
PLATFORMS = ("ios", "android")
REGIONAL_LOCALES = {
    "en_US": "United States", "en_CA": "Canada", "fr_CA": "Canada (French)",
    "en_GB": "United Kingdom", "en_AU": "Australia", "en_NZ": "New Zealand",
    "fr_FR": "France", "de_DE": "Germany", "de_AT": "Austria",
    "it_IT": "Italy", "es_ES": "Spain", "pt_PT": "Portugal",
    "nl_NL": "Netherlands", "nl_BE": "Belgium", "fr_BE": "Belgium (French)",
    "en_IE": "Ireland", "fi_FI": "Finland", "el_GR": "Greece",
    "sv_SE": "Sweden", "pl_PL": "Poland", "ja_JP": "Japan",
    "de_CH": "Switzerland", "fr_CH": "Switzerland (French)"
}

def normalize_region_locale(value):
    # Accept language_REGION or language-REGION, optionally with a script.
    match = re.fullmatch(r"([A-Za-z]{2,3})(?:[-_]([A-Za-z]{4}))?[-_]([A-Za-z]{2}|[0-9]{3})", value)
    if not match:
        raise ToolError("Use a locale with a region, e.g. en_GB or fr_CA.")
    language, script, region = match.groups()
    return "_".join([language.lower()] + ([script.title()] if script else []) + [region.upper()])


class ToolError(Exception):
    pass


def command(args, capture=False, dry=False, stdin=None):
    if dry:
        print(" ".join(shlex.quote(a) for a in args))
        return ""
    result = subprocess.run(args, text=True, input=stdin, stdout=subprocess.PIPE if capture else None,
                            stderr=subprocess.PIPE if capture else None)
    if result.returncode:
        raise ToolError((result.stderr or result.stdout or "Command failed: " + args[0]).strip())
    return result.stdout or ""


def platforms(root):
    ios = any(root.glob("*.xcodeproj")) or any(root.glob("*.xcworkspace"))
    ios = ios or any((root / "ios").glob("*.xcodeproj"))
    android = any((d / n).is_file() for d in (root, root / "android")
                  for n in ("settings.gradle", "settings.gradle.kts",
                            "build.gradle", "build.gradle.kts"))
    return [p for p, found in zip(PLATFORMS, (ios, android)) if found]


def project_root():
    here = Path.cwd().resolve()
    for d in (here, *here.parents):
        if (d / ".git").exists():
            return d
    for d in (here, *here.parents):
        if platforms(d):
            return d
    return here


def config_path(root):
    key = hashlib.sha256(str(root).encode()).hexdigest()
    return Path.home() / ".dt" / "app-language" / (key + ".json")


def global_config_path():
    return Path.home() / ".dt" / "app-language" / "active.json"


def read_config(path):
    return json.loads(path.read_text()) if path.is_file() else {}


def legacy_target():
    # Existing project-only configurations can be reused if unambiguous.
    targets = set()
    for path in global_config_path().parent.glob("*.json"):
        if path == global_config_path():
            continue
        try:
            profile = read_config(path)
        except (OSError, ValueError):
            continue
        for platform in PLATFORMS:
            target = profile.get(platform, {})
            if target.get("app") and target.get("device"):
                targets.add((platform, target["app"], target["device"]))
    if len(targets) == 1:
        platform, app, device = next(iter(targets))
        return {"active": platform, platform: {"app": app, "device": device}}
    return {}


def confirm(message, yes):
    print(message)
    if yes:
        return
    if not sys.stdin.isatty():
        raise ToolError("Confirmation required; pass --yes.")
    if input("Continue? [y/N] ").strip().lower() not in ("y", "yes"):
        raise ToolError("Canceled.")


def validate_app(app):
    if not re.fullmatch(r"[A-Za-z0-9_][A-Za-z0-9_.-]*", app or "") or "." not in app:
        raise ToolError("Provide a valid app identifier with --app or dt alang config.")


def validate_device(device):
    if device and not re.fullmatch(r"[A-Za-z0-9_.:\-\[\]]+", device):
        raise ToolError("Invalid device identifier.")


def write_config(path, config):
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, temporary = tempfile.mkstemp(dir=str(path.parent), prefix=".app-language-")
    try:
        with os.fdopen(fd, "w") as out:
            json.dump(config, out, indent=2)
            out.write("\n")
        os.replace(temporary, path)
    finally:
        if os.path.exists(temporary):
            os.unlink(temporary)


def target_state_path(platform, app, device):
    key = hashlib.sha256(json.dumps([platform, app, device]).encode()).hexdigest()
    return global_config_path().parent / "targets" / (key + ".json")


def remember_target(platform, app, device, language=None, locale=None):
    path = target_state_path(platform, app, device[1])
    state = read_config(path)
    state["device_name"] = device[2]
    state["device_kind"] = device[0]
    if language is not None:
        state["language"] = language
    if locale is not None:
        state["locale"] = locale
    write_config(path, state)


def cached_device(platform, app, requested):
    if not requested:
        return None
    state = read_config(target_state_path(platform, app, requested))
    kind = state.get("device_kind")
    name = state.get("device_name")
    valid_kinds = ("physical", "simulator") if platform == "ios" else ("physical", "emulator")
    if kind in valid_kinds and name:
        return (kind, requested, name)
    return None


def resolve_target_device(platform, app, requested):
    # A launch command addresses the exact saved device, and reports failure
    # if it is unavailable. Never silently switch to another device.
    return cached_device(platform, app, requested) or select_device(platform, requested)


def save_config(path, config, args):
    if not args.platform or not args.app:
        raise ToolError("config requires ios or android and --app ID")
    validate_app(args.app)
    validate_device(args.device)
    target = {"app": args.app, "device": args.device}
    root = project_root()
    source = args.source or (str(root) if args.app in app_candidates(root, args.platform) else None)
    old = config.get(args.platform, {})
    if not source and old.get("app") == args.app:
        source = old.get("source")
    if source:
        target["source"] = str(Path(source).expanduser().resolve())
    active_path = global_config_path()
    active = read_config(active_path) or legacy_target()
    active[args.platform] = target
    active["active"] = args.platform
    save_project = bool(platforms(project_root()) or path.is_file() or args.project)
    if args.dry_run:
        print("Would save global defaults to " + str(active_path))
        if save_project:
            print("Would also save project defaults to " + str(path))
        return
    confirm("Save active app and device for use from any directory?", args.yes)
    write_config(active_path, active)
    # Capture a human-readable name while the selected device is available.
    if args.device:
        try:
            device = getattr(args, "selected_device", None)
            if device is None:
                device = next((d for d in devices_for(args.platform) if d[1] == args.device), None)
            if device:
                remember_target(args.platform, args.app, device)
        except (ToolError, OSError, ValueError):
            pass
    if save_project:
        project = read_config(path)
        project[args.platform] = target
        project["active"] = args.platform
        write_config(path, project)
    print("Saved " + args.platform + " defaults globally.")


def app_candidates(root, platform):
    candidates = set()
    if platform == "ios":
        for d in (root, root / "ios"):
            for p in d.glob("*.xcodeproj/project.pbxproj"):
                for value in re.findall(r'PRODUCT_BUNDLE_IDENTIFIER\s*=\s*"?([A-Za-z0-9_.-]+)"?\s*;', p.read_text()):
                    if not re.search(r"tests?$|testhost$", value, re.I):
                        candidates.add(value)
    else:
        for d in (root, root / "app", root / "android" / "app"):
            for n in ("build.gradle", "build.gradle.kts"):
                p = d / n
                if p.is_file():
                    candidates.update(re.findall(r'applicationId\s*(?:=\s*)?["\']([A-Za-z0-9_.]+)["\']', p.read_text()))
    return sorted(candidates)


def infer_app(root, platform):
    candidates = app_candidates(root, platform)
    if len(candidates) == 1:
        return candidates[0]
    raise ToolError("App ID missing or ambiguous. Run dt alang config or use --app ID.")


def ios_devices():
    devices, errors = [], []
    try:
        data = json.loads(command(["xcrun", "simctl", "list", "devices", "booted", "-j"], True))
        for group in data["devices"].values():
            for d in group:
                if d.get("state") == "Booted" and d.get("isAvailable", True):
                    devices.append(("simulator", d["udid"], d["name"]))
    except (ToolError, OSError, ValueError, KeyError) as exc:
        errors.append(str(exc))
    try:
        data = json.loads(command(["xcrun", "xcdevice", "list", "--timeout", "5"], True))
        for d in data:
            if d.get("available") and not d.get("simulator") and d.get("platform") == "com.apple.platform.iphoneos":
                devices.append(("physical", d["identifier"], d["name"]))
    except (ToolError, OSError, ValueError, KeyError) as exc:
        errors.append(str(exc))
    if errors:
        if not devices:
            raise ToolError("; ".join(errors))
        print("Warning: incomplete device discovery: " + "; ".join(errors), file=sys.stderr)
    return devices


def android_devices():
    devices = []
    for line in command(["adb", "devices", "-l"], True).splitlines():
        parts = line.split()
        if len(parts) >= 2 and parts[1] == "device":
            name = next((x[6:] for x in parts[2:] if x.startswith("model:")), parts[0])
            kind = "emulator" if parts[0].startswith("emulator-") else "physical"
            devices.append((kind, parts[0], name))
    return devices


def devices_for(platform):
    devices = ios_devices() if platform == "ios" else android_devices()
    return sorted(devices, key=lambda d: (d[0] != "physical", d[2].casefold(), d[1]))


def installed_apps(platform, device):
    kind, identifier, _ = device
    apps = {}
    if platform == "ios" and kind == "physical":
        with tempfile.TemporaryDirectory(prefix="dt-al-") as directory:
            path = Path(directory) / "apps.json"
            command(["xcrun", "devicectl", "device", "info", "apps", "--device",
                     identifier, "--json-output", str(path)], capture=True)
            records = json.loads(path.read_text())["result"]["apps"]
            for record in records:
                bundle = record.get("bundleIdentifier")
                if bundle:
                    apps[bundle] = record.get("name") or bundle
    elif platform == "ios":
        listing = command(["xcrun", "simctl", "listapps", identifier], capture=True)
        data = json.loads(command(["plutil", "-convert", "json", "-o", "-", "-"],
                                  capture=True, stdin=listing))
        for bundle, record in data.items():
            if record.get("ApplicationType") == "System":
                continue
            apps[bundle] = record.get("CFBundleDisplayName") or record.get("CFBundleName") or bundle
    else:
        listing = command(["adb", "-s", identifier, "shell", "pm", "list", "packages", "-3"], capture=True)
        for line in listing.splitlines():
            if line.startswith("package:"):
                bundle = line[len("package:"):].strip()
                apps[bundle] = bundle
    return {bundle: name for bundle, name in apps.items()
            if not (platform == "ios" and bundle.startswith("com.apple."))}


def select_device(platform, requested):
    devices = devices_for(platform)
    if requested:
        devices = [d for d in devices if d[1] == requested]
    if len(devices) == 1:
        return devices[0]
    for d in devices:
        print(*d, file=sys.stderr)
    raise ToolError("No unique available device; use --device ID or dt alang config.")


def pick(title, options, default=None):
    """Choose a (value, label) pair with a numbered prompt."""
    if not options:
        raise ToolError("No options available for " + title)
    print(title)
    for index, (value, label) in enumerate(options, 1):
        print("  {}. {}{}".format(index, label, " (default)" if value == default else ""))
    while True:
        response = input("Select number{}: ".format(" [Enter = default]" if default is not None else "")).strip()
        if not response and default is not None:
            return default
        if response.isdigit() and 1 <= int(response) <= len(options):
            return options[int(response) - 1][0]
        print("Choose a number from the list.")


def interactive_config(root, path, config, args):
    print("App language configuration")
    detected = platforms(root)
    if not args.platform:
        default = detected[0] if len(detected) == 1 else config.get("active")
        if default not in PLATFORMS:
            saved_platforms = [p for p in PLATFORMS if p in config]
            default = saved_platforms[0] if len(saved_platforms) == 1 else None
        args.platform = pick("Platform:", [(p, p) for p in PLATFORMS], default)
    saved = config.get(args.platform, {})
    devices = devices_for(args.platform)
    if not devices:
        raise ToolError("No connected devices. Connect a device or boot a simulator.")
    if not args.device:
        options = [(identifier, "{} ({})".format(name, kind))
                   for kind, identifier, name in devices]
        previous = saved.get("device")
        default = previous if any(v == previous for v, _ in options) else None
        if default is None and len(options) == 1:
            default = options[0][0]
        args.device = pick("Device:", options, default)
    device = next((d for d in devices if d[1] == args.device), None)
    if device is None:
        raise ToolError("Selected device is not available.")
    args.selected_device = device
    if not args.app:
        candidates = app_candidates(root, args.platform)
        previous = saved.get("app")
        try:
            installed = installed_apps(args.platform, device)
        except (ToolError, OSError, ValueError, KeyError) as exc:
            print("Warning: could not list installed apps: " + str(exc), file=sys.stderr)
            installed = {}
        # Project IDs and the previous selection precede other installed apps.
        preferred = list(dict.fromkeys(([previous] if previous else []) + candidates))
        ordered = preferred + sorted((a for a in installed if a not in preferred),
                                     key=lambda a: (installed[a].casefold(), a))
        options = []
        for bundle in ordered:
            name = installed.get(bundle, bundle)
            label = "{} — {}".format(name, bundle) if name != bundle else bundle
            options.append((bundle, label))
        options.append(("", "Enter another app ID"))
        default = previous or (candidates[0] if len(candidates) == 1 else None)
        if default is None and len(ordered) == 1:
            default = ordered[0]
        args.app = pick("App:", options, default)
        if not args.app:
            args.app = input("Enter bundle ID / application ID: ").strip()
    validate_app(args.app)
    print("Selected: {} | {} | {}".format(args.platform, args.app, args.device))
    save_config(path, config, args)


def launch_ios(device, app, language, dry, locale=None):
    kind, identifier, _ = device
    if kind == "simulator":
        args = ["xcrun", "simctl", "launch", "--terminate-running-process", identifier, app]
    else:
        args = ["xcrun", "devicectl", "device", "process", "launch",
                "--device", identifier, "--terminate-existing", app]
    overrides = []
    if language and language != "reset":
        overrides.extend(["-AppleLanguages", "(" + language + ")"])
    if locale and locale != "reset":
        overrides.extend(["-AppleLocale", locale])
    if overrides and kind == "physical":
        args.append("--")
    command(args + overrides, dry=dry)


def launch_android(device, app, language, dry):
    adb = ["adb", "-s", device[1], "shell"]
    sdk = command(adb + ["getprop", "ro.build.version.sdk"], True).strip()
    if not sdk.isdigit() or int(sdk) < 33:
        raise ToolError("Android 13+ (API 33) is required.")
    output = command(adb + ["cmd", "package", "resolve-activity", "--brief",
                            "-a", "android.intent.action.MAIN",
                            "-c", "android.intent.category.LAUNCHER", "-p", app], True)
    activity = next((s.strip() for s in reversed(output.splitlines())
                     if re.fullmatch(re.escape(app) + r"/[A-Za-z0-9_.$]+", s.strip())), "")
    if not activity:
        raise ToolError("No installed launcher activity for " + app)
    args = adb + ["cmd", "locale", "set-app-locales", app]
    if language != "reset":
        args += ["--locales", language]
    expected = "" if language == "reset" else language

    def verify():
        actual = command(adb + ["cmd", "locale", "get-app-locales", app], True)
        match = re.search(r"Locales for " + re.escape(app) + r" for user (\d+) are \[([^\]]*)\]", actual)
        if not match or match.group(2).lower() != expected.lower():
            raise ToolError("Locale change could not be verified: " + actual.strip())
        return match.group(1), match.group(2)

    if dry:
        command(args, dry=True)
        command(adb + ["am", "force-stop", app], dry=True)
        command(adb + ["am", "start", "-W", "-n", activity], dry=True)
        command(adb + ["cmd", "locale", "get-app-locales", app], dry=True)
        return

    command(args)
    user, _ = verify()
    command(adb + ["am", "force-stop", "--user", user, app])
    output = command(adb + ["am", "start", "-W", "--user", user, "-n", activity], True)
    if re.search(r"(?im)^\s*(?:Error:|Status:\s*(?!ok\b)\w+)", output):
        raise ToolError("App launch failed: " + output.strip())
    final_user, actual = verify()
    if final_user != user:
        raise ToolError("Android user changed during relaunch; retry the switch.")
    print("Android app locale: " + (actual or "device default") + " | " + app
          + " | user " + user + " | device " + device[1])
    print("Verified persisted locale after relaunch. UI translation depends on the installed app resources.")


MARKER_START = "# dt:app-language start"
MARKER_END = "# dt:app-language end"
SHELL_BLOCK = (
    MARKER_START + "\n"
    'if ! command -v alang >/dev/null 2>&1; then\n'
    '  alang() { command dt alang "$@"; }\n'
    'fi\n'
    'if ! command -v aloc >/dev/null 2>&1; then\n'
    '  aloc() { command dt aloc "$@"; }\n'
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
            raise ToolError("Malformed dt app-language markers in " + str(path) +
                            "; inspect manually before proceeding.")
        if matches and "alang() " in matches[0].group() and "aloc() " in matches[0].group():
            installed.append(path)
        if action == "install":
            # Replace only our marked legacy block; never user-defined commands.
            outside = pattern.sub("", original)
            if re.search(r"(?m)^\s*(?:alias\s+(?:alang|aloc)=|(?:function\s+)?(?:alang|aloc)\s*\(\s*\)|function\s+(?:alang|aloc)\b)", outside):
                raise ToolError("Existing alang or aloc shortcut in " + str(path) + "; not overwriting it.")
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
    message = ("Install" if action == "install" else "Remove") + " dt-owned alang/aloc shortcuts in:\n"
    message += "\n".join("  " + str(path) for path, _ in edits)
    if dry:
        print(message)
        return
    confirm(message, yes)
    for path, contents in edits:
        path.write_bytes(contents.encode("utf-8"))
    if action == "install":
        print("Installed. Run the following in your current terminal (or open a new one):")
        print("  source " + shlex.quote(str(active)))
        print("Then run: alang config; alang fr")
        print("Existing user-defined commands are preserved.")
    else:
        print("Removed. Open a new terminal to clear the shell function.")
        print("Saved app/device configurations have been preserved.")


def print_config_status(project=False, refresh=False, dry=False):
    root = project_root()
    path = config_path(root)
    local = read_config(path)
    active = read_config(global_config_path()) or legacy_target()
    config = local if project else {**local, **active}
    platform = config.get("active")
    if platform not in PLATFORMS:
        configured = [p for p in PLATFORMS if p in config]
        platform = configured[0] if len(configured) == 1 else None
    target = config.get(platform, {})
    if not (platform and target.get("app") and target.get("device")):
        print("Configuration: not configured")
        print("Run: alang config" + (" --project" if project else ""))
        return
    print("Configuration: " + ("project" if project else
                               "global" if platform in active else "project fallback"))
    print("Platform:      " + ("iOS" if platform == "ios" else "Android"))
    print("App ID:        " + target["app"])
    state = read_config(target_state_path(platform, target["app"], target["device"]))
    name = state.get("device_name")
    kind = state.get("device_kind")
    if refresh:
        try:
            device = next((d for d in devices_for(platform) if d[1] == target["device"]), None)
            if device:
                kind, _, name = device
                if not dry:
                    remember_target(platform, target["app"], device)
            else:
                print("Device not available; showing saved metadata.", file=sys.stderr)
        except (ToolError, OSError, ValueError) as exc:
            print("Device refresh unavailable: " + str(exc), file=sys.stderr)
    kind_label = {"physical": "Physical device", "simulator": "Simulator",
                  "emulator": "Emulator"}.get(kind, "Device type unknown")
    print("Device:        " + (name or target["device"]) + " (" + kind_label + ")")
    if not name or not kind:
        print("               (alang status --refresh to look up device)")
    language = state.get("language")
    if language == "reset":
        label = "App default (reset)"
    elif language:
        label = "{} ({})".format(language_name(language), language)
    else:
        label = "Unknown (no recorded switch)"
    print("Last language: " + label)
    if language and language != "reset" and platform == "ios":
        print("               (temporary launch override)")
    locale = state.get("locale")
    print("Last locale:   " + ("Not independently supported on Android" if platform == "android" else
                               "Device default (reset)" if locale == "reset" else
                               locale or "Unknown (no recorded switch)"))


def locale_tags(values):
    return {s.replace("_", "-") for s in values if isinstance(s, str)
            and s.lower() not in ("base", "und", "zxx")
            and re.fullmatch(r"[A-Za-z]{2,3}(?:-[A-Za-z0-9]{2,8})*", s.replace("_", "-"))}


def bundle_languages(bundle, app):
    try:
        with (bundle / "Info.plist").open("rb") as stream:
            info = plistlib.load(stream)
        if info.get("CFBundleIdentifier") != app:
            return set()
        return locale_tags(list(info.get("CFBundleLocalizations", []))
                           + [d.stem for d in bundle.glob("*.lproj") if d.is_dir()]
                           + [info.get("CFBundleDevelopmentRegion")])
    except (OSError, ValueError, TypeError, plistlib.InvalidFileException):
        return set()


def ios_source_languages(root, app):
    if root.suffix == ".app":
        return bundle_languages(root, app)
    # Do not mix catalogs belonging to unrelated app targets.
    if app_candidates(root, "ios") != [app]:
        return set()
    values = []
    skip = {".git", "Pods", "Carthage", "build", "DerivedData", "node_modules", "Tests", "UITests"}
    for directory, dirs, names in os.walk(root):
        dirs[:] = [d for d in dirs if d not in skip and not d.startswith(".")
                   and not d.endswith((".app", ".bundle", ".framework"))]
        folder = Path(directory)
        if folder.suffix == ".lproj" and any(n.endswith((".strings", ".stringsdict", ".storyboard", ".xib")) for n in names):
            values.append(folder.stem)
        for name in names:
            if name.endswith(".xcstrings"):
                try:
                    data = json.loads((folder / name).read_text())
                    values.append(data.get("sourceLanguage"))
                    for entry in data.get("strings", {}).values():
                        values.extend(entry.get("localizations", {}).keys())
                except (OSError, ValueError, AttributeError):
                    continue
    return locale_tags(values)


def android_source_languages(root, app):
    ns = "{http://schemas.android.com/apk/res/android}"
    for module in (root, root / "app", root / "android" / "app"):
        gradle = [module / name for name in ("build.gradle", "build.gradle.kts")]
        if not any(p.is_file() and app in re.findall(
                r'applicationId\s*(?:=\s*)?["\']([A-Za-z0-9_.]+)["\']', p.read_text()) for p in gradle):
            continue
        res = module / "src" / "main" / "res"
        try:
            application = ET.parse(module / "src/main/AndroidManifest.xml").getroot().find("application")
            ref = application.get(ns + "localeConfig", "") if application is not None else ""
            if ref.startswith("@xml/"):
                xml = res / "xml" / (ref.split("/", 1)[1] + ".xml")
                values = locale_tags(e.get(ns + "name") for e in ET.parse(xml).getroot()
                                     if e.tag == "locale")
                if values:
                    return values, "Android localeConfig (source)"
        except (OSError, ET.ParseError):
            pass
        values = []
        for folder in res.glob("values-*"):
            if not folder.is_dir():
                continue
            qual = folder.name[len("values-"):]
            match = re.match(r"^b\+([A-Za-z]{2,3}(?:\+[A-Za-z0-9]{2,8})*)(?:-|$)", qual)
            if match:
                values.append(match.group(1).replace("+", "-"))
            else:
                match = re.match(r"^([a-z]{2})(?:-r([A-Z]{2}|[0-9]{3}))?(?:-|$)", qual)
                if match:
                    values.append(match.group(1) + ("-" + match.group(2) if match.group(2) else ""))
        props = res / "resources.properties"
        if props.is_file():
            match = re.search(r"(?m)^\s*unqualifiedResLocale\s*=\s*(\S+)", props.read_text())
            if match:
                values.append(match.group(1))
        if locale_tags(values):
            return locale_tags(values), "Android resource qualifiers (source; default may be unknown)"
    return set(), ""


def discover_languages(platform, device, app, roots):
    if platform == "ios":
        if device and device[0] == "simulator":
            try:
                bundle = Path(command(["xcrun", "simctl", "get_app_container",
                                       device[1], app, "app"], True).strip())
                values = bundle_languages(bundle, app)
                if values:
                    return values, "installed iOS simulator bundle"
            except (ToolError, OSError, ValueError):
                pass
        for root in roots:
            try:
                values = ios_source_languages(root, app)
                if values:
                    return values, "matching iOS source/build (not installed verification): " + str(root)
            except (OSError, ValueError):
                continue
        builds = Path.home() / "Library/Developer/Xcode/DerivedData"
        pattern = "*/Build/Products/*-iphonesimulator/*.app" if device and device[0] == "simulator" else "*/Build/Products/*-iphoneos/*.app"
        matches = []
        for bundle in builds.glob(pattern):
            values = bundle_languages(bundle, app)
            if values:
                try:
                    matches.append((bundle.stat().st_mtime, str(bundle), values))
                except OSError:
                    pass
        if matches:
            _, path, values = max(matches, key=lambda item: (item[0], item[1]))
            return values, "matching local Xcode build (not installed verification): " + path
    else:
        if device:
            try:
                output = command(["adb", "-s", device[1], "shell", "cmd", "locale",
                                  "get-app-localeconfig", app], True)
                match = re.search(r"(?m)^Locales within the LocaleConfig for " + re.escape(app)
                                  + r" for user \d+ are \[([^\]]*)\]", output)
                if match:
                    values = locale_tags(s.strip() for s in match.group(1).split(","))
                    if values:
                        return values, "Android device localeConfig override"
            except (ToolError, OSError, ValueError):
                pass
        for root in roots:
            try:
                values, source = android_source_languages(root, app)
                if values:
                    return values, source + ": " + str(root)
            except (OSError, ValueError):
                continue
    return set(), ""


def language_options(platform, device, app, root, saved, source=None):
    roots = []
    if source:
        roots.append(Path(source).expanduser().resolve())
    if saved.get("app") == app and saved.get("source"):
        roots.append(Path(saved["source"]))
    if app in app_candidates(root, platform):
        roots.append(root)
    values, origin = discover_languages(platform, device, app, list(dict.fromkeys(roots)))
    if not values:
        return LANGUAGES, "unverified fallback (common codes, not app-specific)"
    return {code: language_name(code) for code in values}, origin


def language_name(code):
    names = {**LANGUAGES, "ar": "Arabic", "bn": "Bengali", "ca": "Catalan",
             "cs": "Czech", "da": "Danish", "fa": "Persian", "he": "Hebrew",
             "hi": "Hindi", "hu": "Hungarian", "id": "Indonesian", "ja": "Japanese",
             "ko": "Korean", "ms": "Malay", "nb": "Norwegian Bokmål", "nn": "Norwegian Nynorsk",
             "no": "Norwegian", "pl": "Polish", "ro": "Romanian", "ru": "Russian",
             "sr": "Serbian", "th": "Thai", "tr": "Turkish", "uk": "Ukrainian",
             "ur": "Urdu", "vi": "Vietnamese", "zh": "Chinese", "fil": "Filipino",
             "iw": "Hebrew", "in": "Indonesian"}
    base, _, variant = code.partition("-")
    return names.get(base.lower(), base) + (" [" + variant + "]" if variant else "")


def main(argv, mode="language"):
    is_locale = mode == "locale"
    cli = "aloc" if is_locale else "alang"
    parser = argparse.ArgumentParser(
        prog=cli,
        usage=cli + " <command|" + mode + "> [options]",
        description="Switch an installed app's language. All commands also work as dt alang.",
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog="""Commands:
  alang <language>          Relaunch in a language, e.g. alang de or alang en
  alang switch              Choose a language by number
  alang config              Choose platform, device and app interactively
  alang list                List app languages (or labeled fallback)
  alang devices             List connected devices
  alang reset               Restore the app's default language behavior
  alang ios <language>      Explicitly target iOS
  alang android <language>  Explicitly target Android
  alang install             Install the direct shell shortcut
  alang uninstall           Remove the shell shortcut
  alang status              Show cached target and last language (no device scan)
  alang status --refresh    Refresh device name and type
  alang help                Show this help

Examples:
  alang de
  alang switch
  alang android fr
  alang ios en --dry-run

Use alang config once, then switch from any directory without confirmation.
If no target is configured, alang switch starts setup automatically.
Use --project to prefer the current project's saved profile.""")
    if is_locale:
        parser.description = "Test an iOS app's region using a temporary AppleLocale launch override."
        parser.epilog = """Commands:
  aloc en_GB           Relaunch with UK regional settings
  aloc fr_CA           Relaunch with Canadian regional settings
  aloc switch          Choose a locale by number
  aloc list            List common regional locales
  aloc reset           Remove only the regional override
  aloc config          Configure the shared app/device target
  aloc status          Show both saved overrides
  aloc devices         List devices
  aloc install         Install both shell shortcuts
  aloc uninstall       Remove both shell shortcuts
  aloc help            Show this help

iOS only for independent locale changes. No device-wide settings are changed.
Language and region overrides are preserved independently on relaunch."""
    parser.add_argument("words", nargs="*", metavar="command|" + mode, help=argparse.SUPPRESS)
    parser.add_argument("--app", metavar="ID", help="Override the saved app identifier")
    parser.add_argument("--device", metavar="ID", help="Override the saved device")
    parser.add_argument("--project", action="store_true", help="Use the current project's saved profile")
    parser.add_argument("--source", metavar="PATH", help="Matching app project or iOS .app bundle; saved by config")
    parser.add_argument("--yes", action="store_true", help="Skip confirmation for config and shell integration changes")
    parser.add_argument("--dry-run", action="store_true", help="Preview without changing app settings")
    parser.add_argument("--refresh", action="store_true", help="Refresh device metadata for status")
    args = parser.parse_args(argv)
    words = args.words
    if words and words[0] == "run":
        words = words[1:]
    args.platform = None
    if words and words[0] in PLATFORMS:
        args.platform, words = words[0], words[1:]
    if not words or words == ["help"]:
        parser.print_help()
        return
    action, rest = words[0], words[1:]
    if action == "configure":  # Backward compatibility.
        action = "config"
    if action in ("devices", "config", "switch", "list") and rest and rest[0] in PLATFORMS and not args.platform:
        args.platform, rest = rest[0], rest[1:]
    if rest:
        parser.error("unexpected arguments: " + " ".join(rest))
    if args.refresh and action != "status":
        parser.error("--refresh is only supported with status")
    if action in ("install", "uninstall", "status"):
        if args.platform or args.app or args.device or (args.project and action != "status"):
            parser.error("shell integration does not accept platform, app or device")
        shell_integration(action, args.yes, args.dry_run)
        if action == "status":
            print_config_status(args.project, args.refresh, args.dry_run)
        return
    if action == "devices":
        for p in ([args.platform] if args.platform else PLATFORMS):
            try:
                for d in devices_for(p):
                    print(p, *d, sep="\t")
            except (ToolError, OSError) as exc:
                if args.platform:
                    raise
                print(p + ": " + str(exc), file=sys.stderr)
        return
    if action not in ("config", "reset", "switch", "list"):
        if is_locale:
            action = normalize_region_locale(action)
        elif not re.fullmatch(r"[A-Za-z]{2,3}(?:-[A-Za-z0-9]{2,8})*", action):
            raise ToolError("Unknown language or command; use dt alang list.")
    if is_locale and action == "list":
        for code, name in sorted(REGIONAL_LOCALES.items()):
            print(code, name, sep="\t")
        return
    root = project_root()
    path = config_path(root)
    local = read_config(path)
    active = read_config(global_config_path()) or legacy_target()
    # Explicit --project opts into local settings; otherwise the active global
    # target takes priority, regardless of the current working directory.
    config = local if args.project else {**local, **active}
    if action == "config":
        if args.platform and args.app and args.device:
            save_config(path, config, args)
        else:
            interactive_config(root, path, config, args)
        return
    detected = platforms(root)
    preferred = config.get("active")
    if preferred not in PLATFORMS:
        configured = [p for p in PLATFORMS if p in config]
        preferred = configured[0] if len(configured) == 1 else None
    platform = args.platform or preferred or (detected[0] if len(detected) == 1 else None)
    saved = config.get(platform, {})
    app = args.app or saved.get("app")
    requested = args.device or saved.get("device")
    if action == "list":
        device = None
        if platform and app and requested:
            try:
                validate_device(requested)
                device = resolve_target_device(platform, app, requested)
            except (ToolError, OSError):
                pass
        if platform and app:
            validate_app(app)
            languages, origin = language_options(platform, device, app, root, saved, args.source)
        else:
            languages, origin = LANGUAGES, "unverified fallback (no configured app)"
        print("Languages: " + origin, file=sys.stderr)
        for code, name in sorted(languages.items()):
            print(code, name, sep="\t")
        return
    # A first-use switch must select and save a target before offering languages.
    if action == "switch" and not (platform and app and requested):
        print("No complete app/device configuration. Starting setup.")
        args.platform, args.app, args.device = platform, app, requested
        interactive_config(root, path, config, args)
        platform, app, requested = args.platform, args.app, args.device
    if not platform:
        raise ToolError("No active target. Run alang config or alang switch.")
    if is_locale and platform != "ios":
        raise ToolError("Independent regional overrides are supported only on iOS; Android per-app locales combine language and region. Use alang for Android language tags.")
    app = app or infer_app(root, platform)
    validate_app(app)
    validate_device(requested)
    device = getattr(args, "selected_device", None) or resolve_target_device(platform, app, requested)
    if action == "switch" and is_locale:
        options = [(code, "{} ({})".format(name, code))
                   for code, name in sorted(REGIONAL_LOCALES.items(), key=lambda item: (item[1].casefold(), item[0]))]
        action = pick("Regional locale:", options)
    elif action == "switch":
        languages, origin = language_options(platform, device, app, root,
                                             config.get(platform, {}), args.source)
        print("Languages: " + origin)
        options = [(code, "{} ({})".format(name, code))
                   for code, name in sorted(languages.items(), key=lambda item: (item[1].casefold(), item[0]))]
        action = pick("Language:", options)
    if platform == "ios":
        state = read_config(target_state_path(platform, app, device[1]))
        language = state.get("language") if is_locale else action
        locale = action if is_locale else state.get("locale")
        launch_ios(device, app, language, args.dry_run, locale)
    else:
        launch_android(device, app, action, args.dry_run)
    if not args.dry_run:
        try:
            remember_target(platform, app, device,
                            language=None if is_locale else action,
                            locale=action if is_locale else None)
        except (OSError, ValueError) as exc:
            print("Warning: could not save last " + mode + ": " + str(exc), file=sys.stderr)


if __name__ == "__main__":
    try:
        main(sys.argv[2:], mode=sys.argv[1])
    except (ToolError, OSError, ValueError, EOFError) as exc:
        print(("aloc" if sys.argv[1] == "locale" else "alang") + ": " + str(exc), file=sys.stderr)
        sys.exit(2)
