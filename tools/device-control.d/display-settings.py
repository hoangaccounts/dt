"""Change History:
2026-12-04 — Add font scale and tap indicator controls.
2026-12-04 — Add native tap style selection, persistence and verified writes.
2026-12-04 — Remove crosshair-only style; migrate saved selections to combined style.
"""
import argparse
import hashlib
import math
from pathlib import Path
import re
import shutil
import sys

from common import (ToolError, command, shell, discover_targets, select_device,
                    remember, shell_integration)

# iOS Dynamic Type body reference sizes (points), default Large = 17.
# Other text styles have their own scaling curves.
SIZES = dict(zip(
    ("extra-small", "small", "medium", "large", "extra-large",
     "extra-extra-large", "extra-extra-extra-large", "accessibility-medium",
     "accessibility-large", "accessibility-extra-large",
     "accessibility-extra-extra-large", "accessibility-extra-extra-extra-large"),
    (14, 15, 16, 17, 19, 21, 23, 28, 33, 40, 47, 53)))
DOMAIN = "com.apple.iphonesimulator"
KEY = "ShowSingleTouches"


def multiplier(value):
    try:
        scale = float(value)
    except ValueError:
        raise ToolError("Font scale must be a positive finite number.")
    if not math.isfinite(scale) or scale <= 0:
        raise ToolError("Font scale must be a positive finite number.")
    return scale


def android_setting(serial, key, value=None):
    user = shell(serial, "am", "get-current-user")
    if not re.fullmatch(r"[0-9]+", user):
        raise ToolError("Could not determine current Android user: " + user)
    args = ("settings", "--user", user)
    if value is not None:
        shell(serial, *args, "put", "system", key, value)
    return shell(serial, *args, "get", "system", key)


def ios_category(identifier):
    raw = command("xcrun", "simctl", "ui", identifier, "content_size").lower()
    # Accept a bare category or a labelled response ending in a category.
    category = raw.rsplit(":", 1)[-1].strip()
    if category not in SIZES:
        raise ToolError("Unrecognized iOS content size: " + raw)
    return category


def font_size(platform, identifier, scale):
    if platform == "android":
        value = android_setting(identifier, "font_scale",
                                str(scale) if scale is not None else None)
        actual = multiplier("1.0" if value == "null" and scale is None else value)
        if scale is not None and not math.isclose(scale, actual, rel_tol=1e-6):
            raise ToolError("Font scale change could not be verified: " + value)
        print(f"Font scale {actual}x (configured) | Android | {identifier}")
        return
    if scale is not None:
        if not min(SIZES.values()) / 17 <= scale <= max(SIZES.values()) / 17:
            raise ToolError("iOS Dynamic Type body scale range is approximately 0.82x–3.12x.")
        category = min(SIZES, key=lambda name: abs(SIZES[name] / 17 - scale))
        command("xcrun", "simctl", "ui", identifier, "content_size", category)
        actual = ios_category(identifier)
        if actual != category:
            raise ToolError("iOS font size change could not be verified: " + actual)
        print(f"Requested {scale}x; nearest iOS Dynamic Type category:")
    else:
        actual = ios_category(identifier)
    print(f"Font size {SIZES[actual] / 17:.2f}x (approximate body scale) | {actual} | {identifier}")


def simulator_preference(action):
    # This is a macOS Simulator.app preference, not a per-device iOS setting.
    # Do not claim support for Xcode Device Hub or restart any running app.
    if sys.platform != "darwin" or not shutil.which("defaults") or not shutil.which("xcode-select"):
        raise ToolError("iOS tap indicators require legacy macOS Simulator.app.")
    developer = Path(command("xcode-select", "-p"))
    if not (developer / "Applications" / "Simulator.app").is_dir():
        raise ToolError("Legacy Simulator.app not found; Device Hub tap indicators are unsupported.")
    if action != "status":
        command("defaults", "write", DOMAIN, KEY, "-bool", "true" if action == "on" else "false")
    try:
        raw = command("defaults", "read", DOMAIN, KEY).lower()
    except ToolError as exc:
        if action == "status" and "does not exist" in str(exc).lower():
            raw = "0"
        else:
            raise
    states = {"1": "on", "0": "off", "true": "on", "false": "off"}
    if raw not in states:
        raise ToolError("Unrecognized Simulator preference: " + raw)
    actual = states[raw]
    if action != "status" and actual != action:
        raise ToolError("Simulator tap preference change could not be verified.")
    print(f"Show taps {actual.upper()} (legacy Simulator host preference; all windows).")
    print("Quit and reopen Simulator.app if needed. Not verified in device video recordings.")


# Android's native indicators are independent system settings.
# No custom size/color is exposed through these settings.
TAP_STYLES = {
    "circle": ("Small circle", ("1", "0")),
    "both": ("Circle + crosshair (with trail and coordinates)", ("1", "1")),
}
TAP_KEYS = ("show_touches", "pointer_location")


def style_path(identifier):
    key = hashlib.sha256(identifier.encode("utf-8")).hexdigest()
    return Path.home() / ".dt" / "st" / "styles" / key


def saved_style(identifier):
    path = style_path(identifier)
    value = path.read_text().strip() if path.is_file() else "circle"
    if value == "crosshair":
        return "both"  # Legacy saved selection; use remaining combined style.
    if value not in TAP_STYLES:
        raise ToolError("Invalid saved tap style; select a new one with st styles.")
    return value


def choose_style(options, requested):
    print("Available styles:")
    for index, (key, label) in enumerate(options.items(), 1):
        print(f"  {index}. {label} [{key}]")
    if requested is None:
        try:
            requested = input(f"Select style [1-{len(options)}]: ").strip()
        except EOFError:
            raise ToolError("No style selected.")
    keys = list(options)
    if requested in keys:
        return requested
    if requested.isascii() and requested.isdigit() and 1 <= int(requested) <= len(keys):
        return keys[int(requested) - 1]
    raise ToolError("Unknown style: " + requested)


def tap_state(identifier):
    values = tuple(android_setting(identifier, key) for key in TAP_KEYS)
    values = tuple("0" if value == "null" else value for value in values)
    if any(value not in ("0", "1") for value in values):
        raise ToolError("Unrecognized Android tap settings: " + str(values))
    return values


def set_tap_state(identifier, desired):
    before = tap_state(identifier)
    changed = []
    try:
        for key, old, value in zip(TAP_KEYS, before, desired):
            if old != value:
                changed.append((key, old))
                actual = android_setting(identifier, key, value)
                if actual != value:
                    raise ToolError("Tap setting change could not be verified: " + key)
        if tap_state(identifier) != desired:
            raise ToolError("Tap indicator changes could not be verified.")
    except (ToolError, OSError):
        for key, old in reversed(changed):
            try:
                if android_setting(identifier, key, old) != old:
                    print("Warning: could not restore " + key, file=sys.stderr)
            except (ToolError, OSError) as exc:
                print("Warning: rollback failed for " + key + ": " + str(exc), file=sys.stderr)
        raise


def show_taps(platform, identifier, action, requested=None):
    if platform == "ios":
        if action == "styles":
            choose_style({"circle": "Small circle (legacy Simulator only)"}, requested)
            simulator_preference("on")
        else:
            simulator_preference(action)
        return
    if action == "styles":
        selected = choose_style({k: v[0] for k, v in TAP_STYLES.items()}, requested)
        set_tap_state(identifier, TAP_STYLES[selected][1])
        remember(style_path(identifier), selected)
    elif action == "on":
        set_tap_state(identifier, TAP_STYLES[saved_style(identifier)][1])
    elif action == "off":
        # Remember an active native style, including one selected via Settings.
        before = tap_state(identifier)
        current = next((key for key, (_, values) in TAP_STYLES.items() if values == before), None)
        if before == ("0", "1"):
            current = "both"  # External or legacy crosshair-only setting.
        set_tap_state(identifier, ("0", "0"))
        if current:
            remember(style_path(identifier), current)
    actual = tap_state(identifier)
    active = next((key for key, (_, values) in TAP_STYLES.items() if values == actual), None)
    label = (TAP_STYLES[active][0] if active else
             "Crosshair only (external or legacy setting)" if actual == ("0", "1") else
             "off; saved: " + TAP_STYLES[saved_style(identifier)][0])
    print(f"Show taps {'ON' if actual != ('0', '0') else 'OFF'} (configured) | Android | {identifier}")
    print("Style: " + label)


def main(tool, argv):
    parser = argparse.ArgumentParser(prog="dt " + tool)
    parser.add_argument("action", help="positive font multiplier or status/switch/install/uninstall"
                        if tool == "fs" else "on/off/status/styles/switch/install/uninstall")
    parser.add_argument("identifier", nargs="?")
    parser.add_argument("--yes", action="store_true")
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args(argv)
    action = args.action
    if action in ("install", "uninstall"):
        if args.identifier:
            parser.error("Unexpected target ID.")
        shell_integration(tool, action, args.yes, args.dry_run)
        return
    if args.yes or args.dry_run:
        parser.error("--yes and --dry-run apply to install/uninstall only.")
    if args.identifier and not (action == "switch" or (tool == "st" and action == "styles")):
        parser.error("Extra argument is only supported with switch or st styles.")
    scale = None
    if action not in ("status", "switch"):
        if tool == "fs":
            scale = multiplier(action)
        elif action not in ("on", "off", "styles"):
            parser.error("Use on, off, status, styles or switch.")
    if not shutil.which("adb") and not shutil.which("xcrun"):
        raise ToolError("Install Android SDK Platform Tools or Xcode.")
    path = Path.home() / ".dt" / tool / "device"
    saved = path.read_text().strip() if path.is_file() else None
    found = discover_targets()
    requested = args.identifier if action == "switch" else None
    if requested and requested not in found:
        matches = [key for key in found if key.split(":", 1)[1] == requested]
        if len(matches) == 1:
            requested = matches[0]
    target = select_device(found, saved, action == "switch", requested, tool=tool)
    platform, identifier = target.split(":", 1)
    if action == "switch":
        print(f"Selected: {found[target]} ({target})")
    elif tool == "fs":
        font_size(platform, identifier, scale)
    else:
        show_taps(platform, identifier, action, args.identifier)
    if target != saved:
        remember(path, target)


if __name__ == "__main__":
    tool = sys.argv[1]
    try:
        main(tool, sys.argv[2:])
    except (ToolError, OSError, KeyboardInterrupt) as exc:
        print(f"{tool}: {exc or 'Cancelled.'}", file=sys.stderr)
        sys.exit(2)
