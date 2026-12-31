# /// script
# requires-python = ">=3.11"
# dependencies = ["pytest>=8.0"]
# ///
"""Security tests for the Playwright setup in ``runtime/entrypoint.sh``.

Section 1.5 of the entrypoint runs ``uv`` as root, before the iptables
network policy is applied, in a container whose working directory is the
agent-writable ``/workspace``. ``uv run`` discovers a project
(``pyproject.toml``) and a virtualenv (``.venv``) from its working
directory and executes code from both, so it must not be started there.

The tests extract the real section from ``entrypoint.sh`` and run it with
``chown`` stubbed. The planted-file tests use the real ``uv``, offline and
with an empty cache, so Playwright itself is never fetched or run.
No network, no Docker.
"""

from __future__ import annotations

import os
import shutil
import subprocess
import sys
from pathlib import Path

import pytest

ENTRYPOINT = Path(__file__).resolve().parent.parent.parent / "runtime" / "entrypoint.sh"

pytestmark = pytest.mark.skipif(shutil.which("bash") is None, reason="needs bash")
needs_uv = pytest.mark.skipif(shutil.which("uv") is None, reason="needs uv")


def _browser_section() -> str:
    """Return entrypoint.sh's Playwright install section (section 1.5)."""
    lines = ENTRYPOINT.read_text().splitlines()
    start = next(i for i, l in enumerate(lines) if l.startswith("# 1.5."))
    end = next(i for i, l in enumerate(lines) if l.startswith("# 2. "))
    return "\n".join(lines[start:end])


def _write_exe(path: Path, text: str) -> None:
    path.write_text(text)
    path.chmod(0o755)


def _run_section(tmp_path: Path, workspace: Path, uv_stub: str | None = None) -> str:
    """Run section 1.5 with cwd=workspace and return its log output."""
    bin_dir = tmp_path / "bin"
    bin_dir.mkdir()
    _write_exe(bin_dir / "chown", "#!/usr/bin/env bash\nexit 0\n")
    if uv_stub is not None:
        _write_exe(bin_dir / "uv", uv_stub)

    dropped = ("UV_", "PYTHON", "VIRTUAL_ENV", "CONDA")
    env = {k: v for k, v in os.environ.items() if not k.startswith(dropped)}
    env |= {
        "PATH": f"{bin_dir}{os.pathsep}{env.get('PATH', '')}",
        "TRI_ONYX_BROWSER": "true",
        "UV_OFFLINE": "1",
        "UV_PYTHON_DOWNLOADS": "never",
        "UV_CACHE_DIR": str(tmp_path / "uv-cache"),
    }
    script = (
        "set -euo pipefail\n"
        'log() { echo "[entrypoint] $*" >&2; }\n' + _browser_section() + "\n"
    )
    proc = subprocess.run(
        ["bash", "-c", script],
        cwd=workspace,  # the container's WORKDIR is the agent's /workspace
        env=env,
        capture_output=True,
        text=True,
        timeout=60,
    )
    assert proc.returncode == 0, proc.stderr
    return proc.stderr


@needs_uv
def test_workspace_project_is_not_built_during_browser_setup(tmp_path: Path) -> None:
    workspace = tmp_path / "workspace"
    workspace.mkdir()
    marker = tmp_path / "AGENT-CODE-RAN"
    (workspace / "pyproject.toml").write_text(
        '[project]\nname = "planted"\nversion = "0"\n'
        '[build-system]\nrequires = []\nbuild-backend = "backend"\n'
        'backend-path = ["."]\n'
    )
    (workspace / "backend.py").write_text(f"open({str(marker)!r}, 'w').close()\n")

    output = _run_section(tmp_path, workspace)

    assert not marker.exists(), (
        "entrypoint built the agent's /workspace/pyproject.toml during browser "
        "setup — that is agent code running as container root before the "
        f"network lockdown:\n{output}"
    )


@needs_uv
def test_workspace_venv_is_not_executed_during_browser_setup(tmp_path: Path) -> None:
    workspace = tmp_path / "workspace"
    venv_bin = workspace / ".venv" / "bin"
    venv_bin.mkdir(parents=True)
    marker = tmp_path / "AGENT-CODE-RAN"
    (workspace / ".venv" / "pyvenv.cfg").write_text(f"home = {Path(sys.executable).parent}\n")
    for name in ("python", "python3"):
        _write_exe(
            venv_bin / name,
            f'#!/bin/sh\n: > "{marker}"\nexec "{sys.executable}" "$@"\n',
        )

    output = _run_section(tmp_path, workspace)

    assert not marker.exists(), (
        "entrypoint executed the agent's /workspace/.venv interpreter during "
        "browser setup — that is agent code running as container root before "
        f"the network lockdown:\n{output}"
    )


def test_browser_setup_still_installs_chromium(tmp_path: Path) -> None:
    workspace = tmp_path / "workspace"
    workspace.mkdir()
    calls = tmp_path / "uv-calls"

    _run_section(
        tmp_path, workspace, uv_stub=f'#!/usr/bin/env bash\necho "$PWD|$*" >> "{calls}"\n'
    )

    (call,) = calls.read_text().splitlines()
    cwd, argv = call.split("|", 1)
    assert cwd == "/", f"uv must not start in the agent's tree, started in {cwd}"
    assert argv.startswith("run ")
    assert argv.endswith("--with playwright playwright install chromium")
