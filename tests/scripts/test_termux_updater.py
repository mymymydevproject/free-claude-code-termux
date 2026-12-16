"""Termux updater packaging checks (no device or network required)."""

import re
import shutil
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
INSTALL = ROOT / "scripts" / "termux" / "install.sh"
UPDATER = ROOT / "scripts" / "termux" / "fcc-update"
UNINSTALL = ROOT / "scripts" / "termux" / "uninstall.sh"


def test_installer_fetches_the_standalone_updater() -> None:
    text = INSTALL.read_text(encoding="utf-8")
    assert "raw.githubusercontent.com/$REPOSITORY/$run_sha/scripts/termux/fcc-update" in text
    assert "FCCUPDATE_EOF" not in text


def test_scripts_need_no_github_cli() -> None:
    # The repo is public: install and update must work with plain curl,
    # with no GitHub account, token, or CLI on the phone.
    pattern = re.compile(r"(^|\W)gh(\W|$)")
    for script in (INSTALL, UPDATER):
        text = script.read_text(encoding="utf-8")
        match = pattern.search(text)
        assert match is None, f"{script.name}: standalone 'gh' token near offset {match.start() if match else -1}"


def test_installer_discovers_builds_through_the_rolling_release() -> None:
    text = INSTALL.read_text(encoding="utf-8")
    assert 'RELEASE="termux-wheelhouse-latest"' in text
    assert "$API/releases/tags/$RELEASE" in text
    assert "browser_download_url" in text
    # Asset names carry "+" that browser_download_url encodes as %2B; saving
    # under the raw name keeps sha256sum -c and pip --find-links happy.
    assert 'asset["name"]' in text


def test_updater_does_not_use_desktop_uv_flow() -> None:
    text = UPDATER.read_text(encoding="utf-8")
    assert "uv tool" not in text
    assert "Alishahryar1/free-claude-code/main/scripts/install.sh" not in text
    assert "FCC_TERMUX_UPDATE_INTERVAL_HOURS" in text


def test_updater_tracks_published_builds_not_the_branch_tip() -> None:
    # Comparing against the branch tip announces "updates" for docs-only
    # commits or failed builds, then installs the same build forever. The
    # rolling release exists only when a build succeeded and was published.
    text = UPDATER.read_text(encoding="utf-8")
    assert 'RELEASE="termux-wheelhouse-latest"' in text
    assert "releases/tags/$RELEASE" in text
    assert "gh run list" not in text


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


def test_installer_exposes_every_agent_launcher_on_path() -> None:
    # The README tells users to run fcc-claude / fcc-codex / ... directly;
    # wrappers must cover every launcher the wheel ships, not a fixed list,
    # and uninstall must remove whatever wrappers exist.
    text = INSTALL.read_text(encoding="utf-8")
    assert '"$venv"/bin/fcc-*' in text
    uninstall = UNINSTALL.read_text(encoding="utf-8")
    assert '"$PREFIX"/bin/fcc-*' in uninstall