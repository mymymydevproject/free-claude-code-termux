#!/data/data/com.termux/files/usr/bin/sh
set -eu

REPOSITORY="mymymydevproject/free-claude-code-termux"
BRANCH="termux"
# Rolling release refreshed by the wheelhouse workflow on every successful
# build; the repo is public, so curl needs no GitHub account or token.
RELEASE="termux-wheelhouse-latest"
API="https://api.github.com/repos/$REPOSITORY"
COPILOT_CLI_VERSION="${FCC_COPILOT_CLI_VERSION:-1.0.83}"
INSTALL_ROOT="$HOME/.fcc/termux"

fail() {
    printf '%sFCC Termux installer: %s%s\n' "$RED" "$*" "$RESET" >&2
    exit 1
}

# ANSI colors on a terminal; plain when piped or redirected so logs stay clean.
if [ -t 1 ]; then
    BOLD=$(printf '\033[1m'); RESET=$(printf '\033[0m')
    RED=$(printf '\033[31m'); GREEN=$(printf '\033[32m'); CYAN=$(printf '\033[36m')
else
    BOLD=''; RESET=''; RED=''; GREEN=''; CYAN=''
fi
section() { printf '\n%s%s== %s ==%s\n' "$BOLD" "$CYAN" "$1" "$RESET"; }
show_banner() {
    printf '\n%s\n' "${CYAN}${BOLD}  █████ █████ █████
  █     █     █
  ████  █     █
  █     █     █
  █     █████ █████${RESET}"
    printf '  %sFree Claude Code%s · %sTermux / Android%s\n' "$BOLD" "$RESET" "$CYAN" "$RESET"
    printf '  native port · prebuilt wheelhouse installer\n'
}

[ "${PREFIX:-}" != "" ] || fail 'Run this script inside Termux.'
case "$PREFIX" in
    */com.termux/files/usr) ;;
    *) fail 'This installer supports native Termux only.' ;;
esac

command -v pkg >/dev/null 2>&1 || fail 'Termux pkg command was not found.'
show_banner
section 'Preparing Termux packages'
pkg install -y curl python python-cryptography python-rpds-py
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
command -v curl >/dev/null 2>&1 || fail 'curl is unavailable.'
command -v npm >/dev/null 2>&1 || fail 'npm is unavailable; install Termux nodejs-lts.'
command -v grun >/dev/null 2>&1 || fail 'glibc-runner is unavailable.'

section 'Finding the latest published wheelhouse build'
release_json=$(curl -fsSL "$API/releases/tags/$RELEASE") \
    || fail "No '$RELEASE' release exists yet. Wait for the wheelhouse workflow to finish (Actions → Build Termux wheelhouse), or run it manually."
run_sha=$(printf '%s' "$release_json" | python -c 'import json,sys; print(json.load(sys.stdin).get("target_commitish",""))')
case "$run_sha" in
    ''|*[!0-9a-f]*) fail "The '$RELEASE' release does not record a build commit (target_commitish: '$run_sha')." ;;
esac
[ "${#run_sha}" -eq 40 ] || fail "The '$RELEASE' release does not record a full build sha (got: '$run_sha')."
branch_sha=$(curl -fsSL "$API/commits/$BRANCH" | python -c 'import json,sys; print(json.load(sys.stdin)["sha"])') \
    || fail 'Could not read the current termux branch commit.'
compare_json=$(curl -fsSL "$API/compare/$run_sha...$branch_sha") || fail 'Could not verify whether the wheelhouse build is compatible with the current branch.'
compare_status=$(printf '%s' "$compare_json" | python -c 'import json,sys; print(json.load(sys.stdin).get("status", ""))')
case "$compare_status" in
    identical|ahead) ;;
    *) fail 'The latest successful wheelhouse build is not an ancestor of the current branch. Run the heavy build before installing.' ;;
esac
changed_paths=$(printf '%s' "$compare_json" | python -c 'import json,sys; print("\n".join(f["filename"] for f in json.load(sys.stdin).get("files", [])))')
# GitHub caps the compare API's changed-file list (~300 entries); a truncated
# list could hide a build-input change, so refuse instead of guessing.
changed_count=$(printf '%s\n' "$changed_paths" | grep -c . || true)
[ "$changed_count" -lt 300 ] || fail 'Too many changed files to verify wheelhouse freshness (GitHub compare caps its file list); re-run the build workflow before installing.'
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
section 'Downloading the prebuilt wheelhouse'
# Release asset downloads are direct (no API rate limit, no token needed).
# Save under the asset's raw name: browser_download_url percent-encodes the
# "+" in wheel versions, which would break sha256sum -c and pip --find-links.
printf '%s' "$release_json" | python -c '
import json, sys
for asset in json.load(sys.stdin).get("assets", []):
    print(asset["name"], asset["browser_download_url"])
' > "$work_dir/assets.txt"
[ -s "$work_dir/assets.txt" ] || fail "The '$RELEASE' release has no assets."
asset_total=$(grep -c . "$work_dir/assets.txt" || true)
asset_index=0
while read -r asset_name asset_url; do
    [ -n "$asset_name" ] || continue
    asset_index=$((asset_index + 1))
    printf '[%s/%s] %s\n' "$asset_index" "$asset_total" "$asset_name"
    curl -fsSL -o "$wheelhouse/$asset_name" "$asset_url" || fail "could not download $asset_name"
done < "$work_dir/assets.txt"
[ -f "$wheelhouse/manifest.json" ] || fail 'The build artifact is incomplete.'
[ -f "$wheelhouse/requirements-termux.txt" ] || fail 'The runtime requirements file is missing.'
[ -f "$wheelhouse/SHA256SUMS" ] || fail 'The wheel checksums are missing.'
(cd "$wheelhouse" && sha256sum -c SHA256SUMS) \
    || fail 'checksum verification failed: a downloaded asset is corrupted or the release was tampered with; re-run the installer, and if it keeps happening, open an issue'
python - "$wheelhouse/manifest.json" "$run_sha" <<'PYMANIFEST'
import json, platform, sys
manifest = json.load(open(sys.argv[1]))
if manifest.get("source_commit") != sys.argv[2]:
    raise SystemExit("Artifact commit does not match the current termux branch.")
if manifest.get("target") != "android_24_arm64_v8a":
    raise SystemExit("Artifact target does not match this installer (expected android_24_arm64_v8a).")
# shortcut: exact match only, because the app wheel pins requires-python to
# the build interpreter (==3.14.10 in pyproject.toml) and a loose 3.14.* check
# would pass here, then fail at pip with a cryptic metadata error after every
# download. Upgrade to a specifier-range check if the pin ever becomes a range.
built_for = str(manifest.get("python", ""))
have = platform.python_version()
if built_for != have:
    raise SystemExit(
        f"Wheelhouse was built for Python {built_for}, but this Termux runs {have}. "
        "The application wheel requires an exact match: wait for a rebuild against "
        "your Python version, or keep Termux's python at the built version."
    )
PYMANIFEST

section 'Installing FCC into an isolated environment'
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

section 'Installing the official Copilot CLI runtime'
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

# Install the Termux updater shipped in this repo (single source of truth:
# scripts/termux/fcc-update), replacing the desktop profile's uv-based one.
# Pinned to the commit the wheelhouse was built from.
curl -fsSL "https://raw.githubusercontent.com/$REPOSITORY/$run_sha/scripts/termux/fcc-update" \
    > "$venv/bin/fcc-update.new" || fail 'could not download scripts/termux/fcc-update'
sh -n "$venv/bin/fcc-update.new" || fail 'downloaded fcc-update failed syntax check'
chmod 700 "$venv/bin/fcc-update.new"
mv -f "$venv/bin/fcc-update.new" "$venv/bin/fcc-update"

# Expose every launcher the wheel ships (fcc-claude, fcc-codex, ...) on PATH:
# the README tells users to run them directly. Looping over the venv's bin
# keeps launchers added upstream covered without editing this script.
for command_path in "$venv"/bin/fcc-*; do
    [ -f "$command_path" ] && [ -x "$command_path" ] || continue
    command_name=${command_path##*/}
    case "$command_name" in *.cmd) continue ;; esac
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

printf '\n%sFCC Termux installation completed.%s\n' "${GREEN}${BOLD}" "$RESET"
printf '%-18s%s\n' 'Start the server:' 'fcc-server'
printf '%-18s%s\n' 'Diagnostics:' 'fcc-doctor'
printf '%-18s%s\n' 'Update:' 'fcc-update'
printf '%-18s%s\n' 'Coding agents:' 'fcc-claude, fcc-codex, fcc-opencode, and more'
printf '%-18s%s\n' 'Admin UI:' 'http://127.0.0.1:8082'
printf '%-18s%s\n' 'GitHub Copilot:' 'Admin UI → Providers → OAuth providers → GitHub Copilot → Connect'
printf '%-18s%s\n' 'Installed build:' "$run_sha"
printf '\nDevice-code login is completed in the Admin UI; this installer does not sign in to your GitHub account.\n'
