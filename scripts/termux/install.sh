#!/data/data/com.termux/files/usr/bin/sh
set -eu

REPOSITORY="mymymydevproject/free-claude-code-termux"
BRANCH="termux"
WORKFLOW="build-termux-wheelhouse.yml"
ARTIFACT="fcc-termux-wheelhouse-arm64-cp314"
COPILOT_CLI_VERSION="1.0.83"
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
[ "$python_version" = "3.14.10" ] || fail "FCC wheelhouse requires Python 3.14.10; Termux currently has $python_version."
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
if manifest.get("target") != "android_24_arm64_v8a" or manifest.get("python") != "3.14.10":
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
touch "$venv/.fcc-installed"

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

ln -sfn "$venv" "$INSTALL_ROOT/current"
for command_name in fcc-server fcc-doctor; do
    cat > "$PREFIX/bin/$command_name" <<EOF
#!/data/data/com.termux/files/usr/bin/sh
exec "$INSTALL_ROOT/current/bin/$command_name" "\$@"
EOF
    chmod 700 "$PREFIX/bin/$command_name"
done

printf '\nFCC Termux installation completed.\n'
printf 'Start the server: fcc-server\n'
printf 'Diagnostics:      fcc-doctor\n'
printf 'Admin UI:         http://127.0.0.1:8082\n'
printf 'GitHub Copilot:   Admin UI → Providers → OAuth providers → GitHub Copilot → Connect\n'
printf 'Device-code login is completed in the Admin UI; this installer does not sign in to your GitHub account.\n'
printf 'Installed build:  %s\n' "$run_sha"
