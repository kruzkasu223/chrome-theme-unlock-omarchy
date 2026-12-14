"""Exercise the watcher with real inotify events and a temporary user unit."""

import json
import os
from pathlib import Path
import subprocess
import tempfile
import time


SOURCE = Path(__file__).resolve().parent.parent / "src"


def wait_for(condition):
    deadline = time.monotonic() + 5
    while time.monotonic() < deadline:
        if condition():
            return
        time.sleep(0.02)
    raise AssertionError("The watcher did not reconcile the policy")


def systemctl(*args, check=True):
    subprocess.run(["systemctl", "--user", *args], check=check)


with tempfile.TemporaryDirectory(prefix="chrome-policy-watch-") as directory:
    root = Path(directory)
    policy_root = root / "policies"
    managed = policy_root / "managed"
    managed.mkdir(parents=True)
    policy = managed / "color.json"
    backup = policy_root / "use-chrome-theme-backup.json"
    helper = root / "helper"
    gate = root / "gated-mv"
    probe = root / "check-sandbox.py"
    unit = root.name + ".service"

    helper.write_text(
        (SOURCE / "use-chrome-theme-policy").read_text()
        .replace("/etc/opt/chrome/policies", str(policy_root))
        .replace("/usr/bin/mv", str(gate))
    )
    helper.chmod(0o755)
    gate.write_text("""#!/usr/bin/bash
set -euo pipefail
fixture=${0%/*}/policies
/usr/bin/mv "$@"
if [[ ${@: -2:1} == "$fixture/managed/color.json" && ! -e $fixture/paused ]]; then
  touch "$fixture/paused"
  for attempt in {1..250}; do
    [[ -e $fixture/resume ]] && exit 0
    sleep .02
  done
  exit 1
fi
""")
    gate.chmod(0o755)
    host_network = os.readlink("/proc/self/ns/net")
    probe.write_text(f"""import errno
import os
from pathlib import Path
import socket

assert not any(Path("/home").iterdir()), "Host home directories are visible"
assert os.readlink("/proc/self/ns/net") != {host_network!r}, "Host network namespace is shared"
status = dict(line.split(":", 1) for line in Path("/proc/self/status").read_text().splitlines())
assert int(status["CapBnd"], 16) == 0, "Capabilities remain available"
try:
    socket.socket(socket.AF_INET).close()
except OSError as error:
    assert error.errno == errno.EAFNOSUPPORT
else:
    raise AssertionError("Internet sockets are allowed")
""")
    # A user manager's notification socket lives under the hidden /run/user.
    # The system service's notification socket is already outside that directory.
    user_runtime = Path(os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}")
    unit_file = root / unit
    unit_file.write_text(
        (SOURCE / "use-chrome-theme.service").read_text()
        .replace("/usr/local/libexec/use-chrome-theme-policy", str(helper))
        .replace("/etc/opt/chrome/policies", str(policy_root))
        .replace(
            "[Service]\n",
            f'[Service]\nBindReadOnlyPaths="{user_runtime / "systemd/notify"}"\n'
            f'ExecStartPre=/usr/bin/python3 "{probe}"\n',
        )
    )

    def write_policy(color):
        staged = root / "incoming.json"
        staged.write_text(json.dumps({"BrowserThemeColor": color, "BrowserColorScheme": "device"}))
        subprocess.run(["install", "-m", "644", "-T", staged, policy], check=True)

    def archived_color():
        return json.loads(backup.read_text())["BrowserThemeColor"] if backup.exists() else None

    try:
        systemctl("link", "--runtime", str(unit_file))
        systemctl("start", unit)
        write_policy("#114455")
        wait_for((policy_root / "paused").exists)
        write_policy("#00abef")
        (policy_root / "resume").touch()
        wait_for(lambda: not policy.exists() and archived_color() == "#00abef")

        # Omarchy or the browser package can recreate the managed directory.
        managed.rename(policy_root / "old-managed")
        managed.mkdir()
        write_policy("#224466")
        wait_for(lambda: not policy.exists() and archived_color() == "#224466")

        systemctl("stop", unit)
        subprocess.run([helper, "restore"], check=True)
        assert json.loads(policy.read_text())["BrowserThemeColor"] == "#224466"
        assert not backup.exists()
    except Exception:
        subprocess.run(["journalctl", "--user", "-u", unit, "-n", "30", "--no-pager"], check=False)
        raise
    finally:
        (policy_root / "resume").touch()
        systemctl("stop", unit, check=False)
        systemctl("disable", "--runtime", unit, check=False)

print("Watcher sandbox, overlapping writes, directory replacement, and policy restore passed.")
