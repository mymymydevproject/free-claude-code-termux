#!/data/data/com.termux/files/usr/bin/sh
# Uninstall the Termux profile of Free Claude Code from this phone.
#
#   sh scripts/termux/uninstall.sh           Remove program files only.
#   sh scripts/termux/uninstall.sh --purge   Also remove ~/.fcc data (config,
#                                            providers, sessions DB). Irreversible.
#
# Stops a running fcc-server first if it is reachable on the default config.
# User data under ~/.fcc (but outside .fcc/termux) is kept unless --purge.
set -eu

PURGE=0
case "${1:-}" in
    --purge) PURGE=1 ;;
    "") ;;
    *) printf 'uninstall: unknown argument: %s\n' "$1" >&2; exit 2 ;;
esac

INSTALL_ROOT="${FCC_TERMUX_INSTALL_ROOT:-$HOME/.fcc/termux}"
PORT="${FCC_PORT:-8082}"

if command -v curl >/dev/null 2>&1; then
    curl -fsS --max-time 3 "http://127.0.0.1:$PORT/health" >/dev/null 2>&1 && {
        printf 'uninstall: fcc-server appears to be running on port %s; stop it first (Ctrl-C in its terminal).\n' "$PORT" >&2
        exit 1
    }
fi

# Glob, not a fixed list: every agent launcher gets a wrapper now, and older
# installs exposed only some of them; remove whatever is there.
rm -f "$PREFIX"/bin/fcc-* "$PREFIX/bin/copilot"

if [ -d "$INSTALL_ROOT" ]; then
    rm -rf "$INSTALL_ROOT/venvs" "$INSTALL_ROOT/copilot-cli" \
           "$INSTALL_ROOT/current" "$INSTALL_ROOT/.current.tmp."* \
           "$INSTALL_ROOT/.last-update-check"
    rmdir "$INSTALL_ROOT" 2>/dev/null || true
fi

if [ "$PURGE" = 1 ]; then
    printf 'uninstall: --purge set; removing %s (config and data).\n' "$HOME/.fcc"
    rm -rf "$HOME/.fcc"
else
    printf 'uninstall: program files removed. Your data in %s was kept.\n' "$HOME/.fcc"
    printf 'uninstall: re-run with --purge to remove it too.\n'
fi
printf 'uninstall: done. Remove the glibc packages with: pkg uninstall glibc-runner openssl-glibc gcc-libs-glibc\n'
