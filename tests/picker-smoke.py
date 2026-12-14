"""Exercise the picker in an active Hyprland and Omarchy desktop session."""

import json
import os
from pathlib import Path
import shlex
import shutil
import subprocess
import tempfile
import time


SOURCE = Path(__file__).resolve().parent.parent
CONFIG = Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config")
PLUGINS = CONFIG / "omarchy/plugins"
MENU_LAYER = "omarchy-menu"
PICKER_LAYER = "omarchy-chrome-theme-unlock"


def run(*args, check=True):
    return subprocess.run(args, check=check, capture_output=True, text=True, timeout=10).stdout


def layers():
    monitors = json.loads(run("hyprctl", "layers", "-j"))
    return {
        layer["namespace"]
        for monitor in monitors.values()
        for level in monitor["levels"].values()
        for layer in level
    }


def wait_for(condition, failure):
    deadline = time.monotonic() + 5
    while time.monotonic() < deadline:
        if condition():
            return
        time.sleep(0.03)
    raise AssertionError(failure)


def shell(*args, check=True):
    return run("omarchy", "shell", "shell", *args, check=check)


def exercise_picker(plugin, picker_layer, status_read):
    shell("summon", plugin)
    wait_for(lambda: picker_layer in layers(), "The picker did not appear")
    wait_for(status_read.exists, "The picker did not read the mode")

    run("omarchy", "menu", "summon", "appearance")
    try:
        wait_for(lambda: MENU_LAYER in layers(), "The Appearance menu did not appear")
        assert picker_layer in layers(), "The Appearance menu removed the picker's surface"
    finally:
        run("omarchy", "menu", "close", check=False)
    wait_for(lambda: MENU_LAYER not in layers(), "The Appearance menu did not close")

    run("wtype", "-k", "Escape")
    wait_for(lambda: picker_layer not in layers(), "Escape did not close the picker")

    status_read.unlink()
    shell("summon", plugin)
    wait_for(lambda: picker_layer in layers(), "The picker did not reopen")
    wait_for(status_read.exists, "The reopened picker did not read the mode")
    run("wtype", "no such theme", "-k", "Return", "-s", "100")
    assert picker_layer in layers(), "Enter closed the picker with no matches"
    run("wtype", "-k", "Escape")
    wait_for(lambda: picker_layer not in layers(), "Escape did not close the filtered picker")

    status_read.unlink()
    shell("summon", plugin)
    wait_for(lambda: picker_layer in layers(), "The picker did not reopen after filtering")
    wait_for(status_read.exists, "The filtered picker did not read the mode")
    run("wtype", "Keep your browser", "-k", "Return")
    wait_for(lambda: picker_layer not in layers(), "Enter did not select the filtered active mode")


if {MENU_LAYER, PICKER_LAYER} & layers():
    raise SystemExit("Close the Omarchy menu and Chrome Theme Unlock picker before running this test.")

with (
    tempfile.TemporaryDirectory(prefix="chrome-theme-picker-", dir=PLUGINS) as directory,
    tempfile.TemporaryDirectory(prefix="chrome-theme-picker-state-") as state,
):
    fixture = Path(directory)
    plugin_id = f"test.{fixture.name}"
    manifest = json.loads((SOURCE / "manifest.json").read_text())
    manifest["id"] = plugin_id
    picker_layer = fixture.name
    (fixture / "manifest.json").write_text(json.dumps(manifest))
    (fixture / "Menu.qml").write_text((SOURCE / "Menu.qml").read_text().replace(PICKER_LAYER, picker_layer))
    shutil.copytree(SOURCE / "i18n", fixture / "i18n")
    (fixture / "src").mkdir()
    controller = fixture / "src/use-chrome-theme"
    status_read = Path(state) / "status-read"
    controller.write_text(f'''#!/usr/bin/bash
[[ $1 == status ]] || exit 1
printf 'chrome\\n'
touch -- {shlex.quote(str(status_read))}
''')
    controller.chmod(0o755)

    shell("rescanPlugins")
    run("omarchy", "plugin", "enable", plugin_id)
    try:
        exercise_picker(plugin_id, picker_layer, status_read)
    finally:
        shell("hide", plugin_id, check=False)
        run("omarchy", "plugin", "disable", plugin_id, check=False)

shell("rescanPlugins")
print("Picker coexistence, dismissal, reopening, filtering, and active-mode selection passed.")
