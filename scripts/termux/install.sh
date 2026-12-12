#!/data/data/com.termux/files/usr/bin/sh
set -eu

REPOSITORY="mymymydevproject/free-claude-code-termux"
BRANCH="termux"
WORKFLOW="build-termux-wheelhouse.yml"
ARTIFACT="fcc-termux-wheelhouse-arm64-cp314"
COPILOT_CLI_VERSION="${FCC_COPILOT_CLI_VERSION:-1.0.83}"
INSTALL_ROOT="$HOME/.fcc/termux"

fail() {
    printf 'FCC Termux installer: %s\n' "$*" >&2
    exit 1
}

[ "${PREFIX:-}" != "" ] || fail 'Run this script inside Termux.'
case "$PREFIX" in
    */com.termux/files/usr) ;;
    *) fail 'This installer supports native Termux only.' ;;
esac

command -v pkg >/dev/null 2>&1 || fail 'Termux pkg command was not found.'
printf '\n== Preparing Termux packages ==\n'
pkg install -y python python-cryptography python-rpds-py gh
pkg install -y glibc-repo
pkg install -y glibc-runner openssl-glibc gcc-libs-glibc
if ! command -v npm >/dev/null 2>&1; then
    pkg install -y nodejs-lts
fi

python_version=$(python -c 'import platform; print(platform.python_version())')
case "$python_version" in
    3.14.*) ;;
    *) fail "FCC wheelhouse requires CPython 3.14.x (abi cp314); Termux currently has $python_version." ;;
esac
command -v gh >/dev/null 2>&1 || fail 'GitHub CLI (gh) is unavailable.'
command -v npm >/dev/null 2>&1 || fail 'npm is unavailable; install Termux nodejs-lts.'
command -v grun >/dev/null 2>&1 || fail 'glibc-runner is unavailable.'

if ! gh auth status -h github.com >/dev/null 2>&1; then
    fail 'Authenticate GitHub CLI first with: gh auth login'
fi

printf '\n== Finding the matching successful Android build ==\n'
run_id=$(gh run list \
    --repo "$REPOSITORY" \
    --workflow "$WORKFLOW" \
    --branch "$BRANCH" \
    --status success \
    --limit 1 \
    --json databaseId \
    --jq '.[0].databaseId // empty')
[ -n "$run_id" ] || fail 'No successful wheelhouse build exists yet. Wait for the GitHub Actions workflow to finish.'
run_sha=$(gh run view "$run_id" --repo "$REPOSITORY" --json headSha --jq .headSha)
branch_sha=$(gh api "repos/$REPOSITORY/commits/$BRANCH" --jq .sha)
compare_json=$(gh api "repos/$REPOSITORY/compare/$run_sha...$branch_sha") || fail 'Could not verify whether the wheelhouse build is compatible with the current branch.'
compare_status=$(printf '%s' "$compare_json" | python -c 'import json,sys; print(json.load(sys.stdin).get("status", ""))')
case "$compare_status" in
    identical|ahead) ;;
    *) fail 'The latest successful wheelhouse build is not an ancestor of the current branch. Run the heavy build before installing.' ;;
esac
changed_paths=$(printf '%s' "$compare_json" | python -c 'import json,sys; print("\n".join(f["filename"] for f in json.load(sys.stdin).get("files", [])))')
while IFS= read -r changed_path; do
    [ -n "$changed_path" ] || continue
    case "$changed_path" in
        pyproject.toml|uv.lock|requirements-termux*.txt|src/*|scripts/termux/export_requirements.py|third_party/android-pydantic-core-ci-tool/*|.github/workflows/build-termux-wheelhouse.yml)
            fail "The wheelhouse is stale because a build input changed: $changed_path. Wait for the heavy workflow to finish."
            ;;
    esac
done <<EOF_CHANGED_PATHS
$changed_paths
EOF_CHANGED_PATHS

tmp_base=${TMPDIR:-$PREFIX/tmp}
mkdir -p "$tmp_base"
work_dir=$(mktemp -d "$tmp_base/fcc-termux.XXXXXX")
cleanup() { rm -rf "$work_dir"; }
trap cleanup EXIT HUP INT TERM
wheelhouse="$work_dir/wheelhouse"
mkdir -p "$wheelhouse"
printf '\n== Downloading the prebuilt wheelhouse ==\n'
gh run download "$run_id" \
    --repo "$REPOSITORY" \
    --name "$ARTIFACT" \
    --dir "$wheelhouse"
[ -f "$wheelhouse/manifest.json" ] || fail 'The build artifact is incomplete.'
[ -f "$wheelhouse/requirements-termux.txt" ] || fail 'The runtime requirements file is missing.'
[ -f "$wheelhouse/SHA256SUMS" ] || fail 'The wheel checksums are missing.'
(cd "$wheelhouse" && sha256sum -c SHA256SUMS)
python - "$wheelhouse/manifest.json" "$run_sha" <<'PYMANIFEST'
import json, sys
manifest = json.load(open(sys.argv[1]))
if manifest.get("source_commit") != sys.argv[2]:
    raise SystemExit("Artifact commit does not match the current termux branch.")
if manifest.get("target") != "android_24_arm64_v8a" or not str(manifest.get("python", "")).startswith("3.14."):
    raise SystemExit("Artifact target or Python version does not match this installer.")
PYMANIFEST

printf '\n== Installing FCC into an isolated environment ==\n'
mkdir -p "$INSTALL_ROOT/venvs"
venv="$INSTALL_ROOT/venvs/$run_sha"
if [ ! -f "$venv/.fcc-installed" ]; then
    rm -rf "$venv"
    python -m venv --system-site-packages "$venv"
    "$venv/bin/python" -m pip install \
        --no-deps --no-index --find-links "$wheelhouse" \
        -r "$wheelhouse/requirements-termux.txt"
    app_wheel=$(find "$wheelhouse" -maxdepth 1 -type f -name 'free_claude_code-*.whl' -print -quit)
    [ -n "$app_wheel" ] || fail 'The Free Claude Code application wheel is missing.'
    "$venv/bin/python" -m pip install \
        --no-deps --no-index --find-links "$wheelhouse" "$app_wheel"
fi

"$venv/bin/python" - <<'PY'
import audioop
import aiohttp
import copilot
import fastapi
import importlib.metadata
import discord
import jiter
import pydantic_core
from pydantic_core import SchemaValidator, core_schema
from copilot import CopilotClient, RuntimeConnection
from free_claude_code.api.app import create_app
assert callable(create_app)
from free_claude_code.providers.github_copilot.auth import CopilotAuthManager
from free_claude_code.providers.github_copilot.sdk import SdkRuntime
assert SchemaValidator(core_schema.int_schema()).validate_python("42") == 42
print("Python runtime smoke test: OK")
print("pydantic-core:", pydantic_core.__version__)
print("jiter:", importlib.metadata.version("jiter"))
print("Discord:", importlib.metadata.version("discord.py"))
print("Copilot SDK import: OK")
PY
"$venv/bin/fcc-server" --version
"$venv/bin/fcc-doctor" --help >/dev/null
printf '%s\n' "$run_sha" > "$venv/.fcc-installed"

printf '\n== Installing the official Copilot CLI runtime ==\n'
copilot_prefix="$INSTALL_ROOT/copilot-cli"
mkdir -p "$copilot_prefix"
if [ ! -f "$copilot_prefix/package.json" ]; then
    printf '{"private":true,"name":"fcc-termux-copilot-runtime"}\n' > "$copilot_prefix/package.json"
fi
npm install --prefix "$copilot_prefix" --force --no-audit --no-fund \
    "@github/copilot-linux-arm64@$COPILOT_CLI_VERSION"
copilot_native="$copilot_prefix/node_modules/@github/copilot-linux-arm64/copilot"
[ -x "$copilot_native" ] || fail 'The official Copilot ARM64 executable was not installed.'
copilot_linker="$PREFIX/glibc/lib/ld-linux-aarch64.so.1"
[ -x "$copilot_linker" ] || fail 'The glibc dynamic linker was not found; install glibc-runner again.'
copilot_ca_bundle="$PREFIX/etc/tls/cert.pem"
[ -r "$copilot_ca_bundle" ] || fail "Termux CA bundle is missing or unreadable: $copilot_ca_bundle"
cat > "$PREFIX/bin/copilot" <<EOF
#!/data/data/com.termux/files/usr/bin/sh
# Rustls on Android/Termux cannot discover Android's CA store automatically.
export SSL_CERT_FILE="$copilot_ca_bundle"
exec "$PREFIX/bin/grun" -s "$copilot_linker" --library-path "$PREFIX/glibc/lib" "$copilot_native" "\$@"
EOF
chmod 700 "$PREFIX/bin/copilot"
copilot_version=$("$PREFIX/bin/copilot" --no-auto-update --version 2>&1) || fail "Copilot CLI could not start through glibc-runner: $copilot_version"
printf '%s\n' "$copilot_version" | grep -Eq "^GitHub Copilot CLI $COPILOT_CLI_VERSION\.?$" || fail "Unexpected Copilot CLI version: $copilot_version"

previous=""
if [ -L "$INSTALL_ROOT/current" ]; then
    previous=$(readlink "$INSTALL_ROOT/current" || true)
fi
# Atomic symlink flip: build the new link next to `current` and rename over it,
# so a crash mid-switch never leaves a dangling current/ for running wrappers.
tmp_link="$INSTALL_ROOT/.current.tmp.$$"
ln -sfn "$venv" "$tmp_link"
mv -Tf "$tmp_link" "$INSTALL_ROOT/current" 2>/dev/null || ln -sfn "$venv" "$INSTALL_ROOT/current"

# Replace the desktop profile's fcc-update (uv-based, wrong on Termux) with the
# Termux updater shipped in this repo. Keep the two in sync: tests/scripts
# compares the embedded copy below against scripts/termux/fcc-update.
cat > "$INSTALL_ROOT/current/bin/fcc-update" <<'FCCUPDATE_EOF'
#!/data/data/com.termux/files/usr/bin/sh
# fcc-update (Termux profile only): keep this phone on the newest successful
# wheelhouse build of the Termux fork.
#
#   fcc-update              Check (at most once per interval) and install if newer.
#   fcc-update --check      Report only. Exit 0 = up to date, 1 = update available.
#   fcc-update --update-now Force a check and install now, ignoring the interval.
#   fcc-update --status     Same report as --check, always exits 0.
#
# The default interval is 12 h (FCC_TERMUX_UPDATE_INTERVAL_HOURS). The actual
# install is delegated to scripts/termux/install.sh at the tip of the branch,
# which re-validates the wheelhouse, smoke-tests it, and only then flips the
# `current` symlink. This script never installs from a stale artifact.
set -eu

REPOSITORY="${FCC_TERMUX_REPO:-mymymydevproject/free-claude-code-termux}"
BRANCH="${FCC_TERMUX_BRANCH:-termux}"
INSTALL_ROOT="${FCC_TERMUX_INSTALL_ROOT:-$HOME/.fcc/termux}"
INTERVAL_HOURS="${FCC_TERMUX_UPDATE_INTERVAL_HOURS:-12}"
STAMP_FILE="$INSTALL_ROOT/.last-update-check"
MODE="update"
FORCE=0
ASSUME_YES=0

case "${1:-}" in
    --check) MODE="check" ;;
    --status) MODE="status" ;;
    --update-now|--force) FORCE=1 ;;
    --yes|-y) ASSUME_YES=1 ;;
    "") ;;
    *) printf 'fcc-update: unknown argument: %s\n' "$1" >&2; exit 2 ;;
esac
case "${2:-}" in
    --yes|-y) ASSUME_YES=1 ;;
    --update-now|--force) FORCE=1 ;;
    "") ;;
    *) printf 'fcc-update: unknown argument: %s\n' "$2" >&2; exit 2 ;;
esac

fail() { printf 'fcc-update: %s\n' "$*" >&2; exit 1; }

command -v gh >/dev/null 2>&1 || fail 'gh CLI not found; run: pkg install gh && gh auth login'

installed_sha() {
    # Older installs left an empty marker file; the venv dir name is the sha.
    if [ -s "$INSTALL_ROOT/current/.fcc-installed" ]; then
        cat "$INSTALL_ROOT/current/.fcc-installed"
    elif [ -L "$INSTALL_ROOT/current" ]; then
        basename "$(readlink "$INSTALL_ROOT/current")"
    else
        printf 'none'
    fi
}

latest_sha() {
    gh api "repos/$REPOSITORY/commits/$BRANCH" --jq .sha 2>/dev/null || return 1
}

stamp_age_hours() {
    [ -f "$STAMP_FILE" ] || return 1
    now=$(date +%s)
    mtime=$(stat -c %Y "$STAMP_FILE" 2>/dev/null || date -r "$STAMP_FILE" +%s 2>/dev/null) || return 1
    case "$mtime" in ''|*[!0-9]*) return 1 ;; esac
    printf '%s' $(( (now - mtime) / 3600 ))
}

touch_stamp() {
    mkdir -p "$INSTALL_ROOT"
    : > "$STAMP_FILE" 2>/dev/null || true
}

current_sha=$(installed_sha)
case "$current_sha" in
    none|'') fail "no FCC Termux install found under $INSTALL_ROOT; run the installer first" ;;
esac

if [ "$MODE" = update ] && [ "$FORCE" = 0 ]; then
    age=$(stamp_age_hours || printf '999')
    if [ "$age" -lt "$INTERVAL_HOURS" ]; then
        printf 'fcc-update: checked %sh ago (interval %sh). Nothing to do; use --update-now to force.\n' "$age" "$INTERVAL_HOURS"
        exit 0
    fi
fi

printf 'fcc-update: checking %s (%s) ...\n' "$REPOSITORY" "$BRANCH"
new_sha=$(latest_sha) || fail "could not read $BRANCH tip via gh (auth expired?)"
touch_stamp

if [ "$new_sha" = "$current_sha" ]; then
    printf 'fcc-update: already on the newest build (%s).\n' "$current_sha"
    exit 0
fi

printf 'fcc-update: update available: %s -> %s\n' "$current_sha" "$new_sha"
if [ "$MODE" = check ]; then
    exit 1
fi
if [ "$MODE" = status ]; then
    exit 0
fi

if [ "$ASSUME_YES" = 0 ] && [ -t 0 ]; then
    printf 'fcc-update: install the newest wheelhouse build now? [y/N] '
    read -r answer
    case "${answer}" in y|Y|yes|YES) ;; *) printf 'fcc-update: skipped. Run fcc-update --update-now to install later.\n'; exit 0 ;; esac
fi

tmp_base=${TMPDIR:-$PREFIX/tmp}
mkdir -p "$tmp_base"
installer=$(mktemp "$tmp_base/fcc-install.XXXXXX")
trap 'rm -f "$installer"' EXIT HUP INT TERM
gh api -H 'Accept: application/vnd.github.raw' \
    "repos/$REPOSITORY/contents/scripts/termux/install.sh?ref=$BRANCH" > "$installer" \
    || fail 'could not download scripts/termux/install.sh'
sh -n "$installer" || fail 'downloaded installer failed syntax check; aborting'
printf 'fcc-update: installing %s ...\n' "$new_sha"
sh "$installer"
printf 'fcc-update: done. Restart fcc-server to run the new build (running processes keep the old code).\n'
FCCUPDATE_EOF
chmod 700 "$INSTALL_ROOT/current/bin/fcc-update"

for command_name in fcc-server fcc-doctor fcc-update; do
    cat > "$PREFIX/bin/$command_name" <<EOF
#!/data/data/com.termux/files/usr/bin/sh
exec "$INSTALL_ROOT/current/bin/$command_name" "\$@"
EOF
    chmod 700 "$PREFIX/bin/$command_name"
done

# Prune superseded venvs (keep the newest two: current + previous for rollback).
keep_count=0
for candidate in $(ls -td "$INSTALL_ROOT"/venvs/* 2>/dev/null); do
    keep_count=$((keep_count + 1))
    if [ "$keep_count" -gt 2 ] && [ "$candidate" != "$venv" ] && [ "$candidate" != "$previous" ]; then
        rm -rf "$candidate"
    fi
done

printf '\nFCC Termux installation completed.\n'
printf 'Start the server: fcc-server\n'
printf 'Diagnostics:      fcc-doctor\n'
printf 'Update phone:       fcc-update\n'
printf 'Admin UI:         http://127.0.0.1:8082\n'
printf 'GitHub Copilot:   Admin UI → Providers → OAuth providers → GitHub Copilot → Connect\n'
printf 'Device-code login is completed in the Admin UI; this installer does not sign in to your GitHub account.\n'
printf 'Installed build:  %s\n' "$run_sha"
