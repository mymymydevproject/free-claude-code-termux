"""Termux updater packaging checks (no device or network required)."""

import shutil
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
INSTALL = ROOT / "scripts" / "termux" / "install.sh"
UPDATER = ROOT / "scripts" / "termux" / "fcc-update"
UNINSTALL = ROOT / "scripts" / "termux" / "uninstall.sh"


def test_installer_fetches_the_standalone_updater() -> None:
    text = INSTALL.read_text(encoding="utf-8")
    assert "contents/scripts/termux/fcc-update?ref=$run_sha" in text
    assert "FCCUPDATE_EOF" not in text


def test_updater_does_not_use_desktop_uv_flow() -> None:
    text = UPDATER.read_text(encoding="utf-8")
    assert "uv tool" not in text
    assert "Alishahryar1/free-claude-code/main/scripts/install.sh" not in text
    assert "FCC_TERMUX_UPDATE_INTERVAL_HOURS" in text


def test_updater_tracks_successful_builds_not_the_branch_tip() -> None:
    # Comparing against the branch tip announces "updates" for docs-only
    # commits or failed builds, then installs the same build forever.
    text = UPDATER.read_text(encoding="utf-8")
    assert "gh run list" in text
    assert "--status success" in text
    assert 'gh api "repos/$REPOSITORY/commits/$BRANCH"' not in text


def test_installer_pins_python_to_the_built_version() -> None:
    text = INSTALL.read_text(encoding="utf-8")
    assert "platform.python_version()" in text
    assert 'startswith("3.14.")' not in text


def test_termux_scripts_pass_sh_syntax_check() -> None:
    sh = shutil.which("sh")
    if sh is None:
        return
    for script in (INSTALL, UPDATER, UNINSTALL):
        result = subprocess.run(
            [sh, "-n", str(script)], capture_output=True, text=True, check=False
        )
        assert result.returncode == 0, f"{script}: {result.stderr}"


def test_installer_flips_current_atomically_and_prunes() -> None:
    text = INSTALL.read_text(encoding="utf-8")
    assert 'mv -Tf "$tmp_link" "$INSTALL_ROOT/current"' in text
    assert "Prune superseded venvs" in text