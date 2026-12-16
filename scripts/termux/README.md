# Native Termux build

This profile targets **Termux on Android ARM64**, CPython **3.14.10**, and Android API 24+.
The phone installs prebuilt wheels only; native compilation happens in one GitHub Actions workflow.

## Build and install

1. Push the `termux` branch and wait for **Build Termux wheelhouse (Android ARM64)** to succeed.
2. Authenticate GitHub CLI on the phone once (`gh auth login`). The repository is private, so `gh` is used both to fetch the installer and to download the matching Actions artifact.
3. Run this single command in Termux; it fetches and immediately executes `scripts/termux/install.sh` without cloning the repository:

   ```sh
   gh api -H 'Accept: application/vnd.github.raw' 'repos/mymymydevproject/free-claude-code-termux/contents/scripts/termux/install.sh?ref=termux' | sh
   ```

   Alternatively, clone the repository and run `sh scripts/termux/install.sh` manually.

The installer refuses to use an artifact built from an older commit. It verifies wheel checksums, installs into a versioned virtual environment, and only then updates the `current` pointer.

## GitHub Copilot OAuth

FCC already implements GitHub Copilot device-code OAuth through the official Copilot SDK. On Termux, the installer additionally installs the official `@github/copilot-linux-arm64` **1.0.83** runtime and creates a small `copilot` launcher that invokes it through `glibc-runner`. The launcher explicitly points Rustls to Termux’ CA bundle (`$PREFIX/etc/tls/cert.pem`); without `SSL_CERT_FILE`, the native CLI can fail before device-code login with `request failed: builder error`. This also applies to the CLI subprocess started by the FCC panel. The launcher avoids the npm platform selector, which does not recognize Android as Linux.

The installer checks `copilot --no-auto-update --version`; it does not authenticate or access the user's account. To connect, start FCC and use **Admin UI → Providers → OAuth providers → GitHub Copilot → Connect**. Complete the displayed device-code flow in the browser.

The Copilot executable is a Linux/glibc binary, not an Android-native binary. It therefore requires the Termux glibc repository, `glibc-runner`, and the glibc OpenSSL 3 libraries. The installer checks that runtime before finishing.

## Android dependency profile

- `pydantic-core`, `jiter`, and `audioop-lts` are built together in the single Actions workflow.
- `cffi`, `cryptography`, and `rpds-py` are provided by Termux packages and exposed to the FCC virtual environment with `--system-site-packages`.
- `tiktoken` is omitted on Android because FCC already has an approximate token-count fallback.
- FastAPI's CLI/cloud extras are omitted; FCC uses the base FastAPI server.
- NVIDIA Riva / `grpcio-tools` are not part of the Android runtime profile. The rest of the core server, Telegram, Discord, and Copilot integration remain in the dependency set.

The upstream project remains AGPL-3.0-only. This Termux profile does not change the upstream repository.


## Updates (`fcc-update`)

The installer puts a Termux-native `fcc-update` in `$PREFIX/bin` (the desktop
profile's uv-based updater is replaced inside the venv by a copy fetched from
this repo at install time — `scripts/termux/fcc-update` is the single source).
It checks the newest *successful* wheelhouse build at most once every 12 h
(`FCC_TERMUX_UPDATE_INTERVAL_HOURS`) and delegates the install to `install.sh`
above, so stale artifacts are never used:

```sh
fcc-update               # check (12 h interval) and install if newer
fcc-update --check       # report only (exit 1 = update available)
fcc-update --update-now  # force a check + install now
```

GitHub Actions artifacts expire after 30 days. If the newest successful build
is older than that (quiet repository), trigger **Build Termux wheelhouse**
manually (Actions → Run workflow) before installing or updating.

After updating, restart `fcc-server`; the running process keeps the old code.

## Uninstall

```sh
sh scripts/termux/uninstall.sh          # program files only; keeps ~/.fcc data
sh scripts/termux/uninstall.sh --purge  # also removes ~/.fcc (config + data)
```

## Owner tooling stays out of this repo

Syncing this fork from upstream and dispatching the wheelhouse build are
maintainer operations. They are intentionally **not** shipped in this
repository (no tokens, no dispatch code): the maintainer runs a private,
local-only admin updater on their own device. The scheduled
`sync-upstream-termux.yml` workflow covers the unattended 12 h cadence, and
the Admin UI of a normal install has no owner/dispatch surface.
