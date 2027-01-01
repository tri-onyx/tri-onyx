# /// script
# requires-python = ">=3.11"
# dependencies = ["pytest>=8.0"]
# ///
"""Security tests for the browser capability setup in ``runtime/entrypoint.sh``.

Section 3 of the entrypoint runs as root and prepares a snapshot directory
inside ``/workspace``, which the agent controls and which persists between
sessions. Root must not change the ownership of anything reached through a
path the agent can replace with a symlink.

The tests run the real section from ``entrypoint.sh`` with its container
paths moved under ``tmp_path``. ``chown`` is stubbed to record which files
it would affect, and ``gosu`` to run its command marked as unprivileged,
so neither root nor Docker is needed.
"""

from __future__ import annotations

import os
import shutil
import subprocess
from pathlib import Path

import pytest

ENTRYPOINT = Path(__file__).resolve().parent.parent.parent / "runtime" / "entrypoint.sh"

pytestmark = pytest.mark.skipif(shutil.which("bash") is None, reason="needs bash")

# Logs the file each operand resolves to, as chown(1) without -h would.
CHOWN_STUB = """#!/usr/bin/env bash
[ -n "${AS_AGENT:-}" ] && exit 0
owner_seen=""
for arg in "$@"; do
    case "$arg" in -*) continue ;; esac
    if [ -z "$owner_seen" ]; then owner_seen=1; continue; fi
    realpath -m "$arg" >> "$CHOWN_LOG"
done
"""

GOSU_STUB = """#!/usr/bin/env bash
shift
AS_AGENT=1 exec "$@"
"""


def _browser_section(root: Path) -> str:
    """Return section 3 with every container path moved under ``root``."""
    lines = ENTRYPOINT.read_text().splitlines()
    start = next(i for i, l in enumerate(lines) if l.startswith("# 3. "))
    end = next(i for i, l in enumerate(lines) if l.startswith("# 4. "))
    section = "\n".join(lines[start:end])
    for path in ("/workspace", "/home/tri_onyx", "/opt/tri_onyx", "/usr/local/bin"):
        section = section.replace(path, f"{root}{path}")
    return section


@pytest.fixture
def container(tmp_path: Path) -> Path:
    root = tmp_path.resolve() / "container"
    for path in ("workspace", "home/tri_onyx", "opt/tri_onyx", "usr/local/bin", "etc"):
        (root / path).mkdir(parents=True)
    (root / "opt/tri_onyx/browser-stealth.js").write_text("")
    return root


def _chowned_by_root(container: Path) -> list[Path]:
    """Run the browser setup and return the files root changed the owner of."""
    stubs = container.parent / "stubs"
    stubs.mkdir()
    for name, text in (("chown", CHOWN_STUB), ("gosu", GOSU_STUB)):
        (stubs / name).write_text(text)
        (stubs / name).chmod(0o755)
    chown_log = container.parent / "chown.log"
    chown_log.touch()

    script = (
        "set -euo pipefail\n"
        'log() { echo "[entrypoint] $*" >&2; }\n' + _browser_section(container) + "\n"
    )
    proc = subprocess.run(
        ["bash", "-c", script],
        env=os.environ
        | {
            "PATH": f"{stubs}{os.pathsep}{os.environ['PATH']}",
            "CHOWN_LOG": str(chown_log),
            "TRI_ONYX_BROWSER": "true",
            "TRI_ONYX_AGENT_NAME": "tester",
        },
        capture_output=True,
        text=True,
        timeout=30,
    )
    assert proc.returncode == 0, proc.stderr
    return [Path(line) for line in chown_log.read_text().splitlines()]


def test_planted_output_dir_symlink_does_not_give_agent_a_system_dir(
    container: Path,
) -> None:
    system_dir = container / "etc"
    (container / "workspace/.playwright-cli").symlink_to(system_dir)

    chowned = _chowned_by_root(container)

    assert system_dir not in chowned, (
        "entrypoint followed the agent's /workspace/.playwright-cli symlink as "
        "root and gave tri_onyx ownership of the system directory behind it"
    )


def test_browser_setup_still_creates_output_dir(container: Path) -> None:
    chowned = _chowned_by_root(container)

    assert (container / "workspace/.playwright-cli").is_dir()
    # The stub is wired up: the root-owned setup files are still handed over.
    assert container / "home/tri_onyx/.playwright-cli.config.json" in chowned
