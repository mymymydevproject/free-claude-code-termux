# Termux compatibility audit

Status (updated 2026-12-12): the unified wheelhouse workflow and installer are
complete and device-validated (successful CI builds since 2026-12-04; the
maintainer's phone runs the 2026-12-09 build). Remaining work is operational:
the 12-hourly upstream sync (`.github/workflows/sync-upstream-termux.yml`),
opt-in GitHub Release publishing from the build workflow, and the
`fcc-update` client updater (`scripts/termux/fcc-update`). The findings below
are the original 2026-12-03 audit snapshot, kept for history.

## Target device

- Android 15, aarch64 / arm64-v8a
- Termux CPython 3.14.10
- Python reports `sys.platform == "android"`
- `sysconfig.get_platform()`: `android-24-arm64_v8a`
- Compatible wheel tag includes `cp314-cp314-android_24_arm64_v8a`

## Audited upstream snapshot

- Repository: https://github.com/Alishahryar1/free-claude-code
- Commit: `88a00ba0388e7658b4bfe4bb36ac66418dd5ce62`
- Date: 2026-12-03
- Python requirement: exactly `3.14.10`

## Findings

### Native and platform-sensitive dependencies

The locked dependency metadata contains an Android wheel for `aiohttp==3.14.5` (`android_24_arm64_v8a`). The audited lock has no Android wheel for the following important packages:

- `pydantic-core==2.50.4`
- `tiktoken==0.14.0`
- `grpcio==1.85.1`
- `grpcio-tools==1.85.1`
- `audioop-lts==0.2.2`
- `fastar==0.11.0`
- Several `aiohttp` transitive packages with native accelerators, including `frozenlist`, `multidict`, `propcache`, and `yarl`

A normal Linux aarch64 wheel is not an Android wheel: Termux uses Bionic and the Android wheel tags.

### Runtime usage

- `pydantic-core` is required by Pydantic/FastAPI and is imported directly by `src/free_claude_code/api/app.py`. A compatible Android wheel is a hard requirement.
- `tiktoken` is loaded lazily by `core/token_estimation.py`. If unavailable, the project logs a warning and uses an approximate token-count fallback. It is a candidate for omission on Android.
- `nvidia-riva-client` is imported lazily only by the NVIDIA NIM voice provider. Its dependency chain adds `grpcio` and `grpcio-tools`. This feature can be separated from the Android core install if the Termux build does not enable NVIDIA Riva voice.
- `aiohttp` is used by web tools, Codex login, and Discord messaging; it cannot simply be removed from the core install.
- `fastapi[standard]` pulls extra CLI/desktop-oriented dependencies, including `fastar`. The audited source did not show use of FastAPI CLI, `EmailStr`, `UploadFile`, `File()`, or `Form()`. Replacing the extra with base FastAPI plus the explicitly needed server dependencies is a candidate, subject to tests.
- `discord.py` pulls `audioop-lts` for Python 3.14. Discord support should be preserved if practical; the small native dependency can be handled separately rather than silently dropping Discord.

### Existing Termux packages

Already installed:
- `python-grpcio==1.86.0`
- `python-cryptography==51.0.1`

Available in the configured Termux repository search:
- `python-greenlet`

No matching package was found in the package searches for:
- `pydantic-core`
- `tiktoken`
- `aiohttp`
- `grpcio-tools`
- `sqlalchemy`

The installed system packages are not automatically visible inside a normal isolated virtual environment. Any plan to reuse them must explicitly configure and test the environment; do not assume they satisfy an isolated uv environment.

### Dry-run diagnostics

- `uv sync --dry-run --no-dev` resolved the lock and planned 92 packages; it did not install anything.
- `uv sync --dry-run --no-dev --no-build` stopped at `grpcio==1.85.1`, which has no Android binary distribution in the lock.
- After excluding the Riva/grpc, tiktoken, pydantic-core, and selected optional native packages for diagnosis, the next blocker was `audioop-lts`; after excluding that, the next blocker was `fastar`, pulled by FastAPI's standard extra.
- No package installation or source compilation was performed.

## Recommended implementation direction

1. Keep the upstream source snapshot and its license notices intact; apply narrowly scoped Android/Termux patches.
2. Build Android wheels in GitHub Actions, not on the phone. For `pydantic-core`, use the established Android cross-build pattern: exact Termux Python metadata and `libpython`, Android NDK, Rust Android target, Maturin, wheel retagging, and a real Termux smoke test.
3. Start with the mandatory `pydantic-core` wheel. Then decide which other native dependencies need wheels versus optional-feature exclusion or pure-Python fallbacks.
4. Keep `tiktoken` optional on Android unless later testing shows its accuracy is essential.
5. Separate NVIDIA Riva/gRPC voice support from the minimum Termux install; preserve the feature for platforms where its dependencies are available.
6. Reduce unnecessary FastAPI extras on Android, but keep the same server behavior and verify it with tests.
7. Test the produced wheels and the actual application inside Termux. CI success on ordinary Linux is not evidence of Android/Bionic compatibility.

## Safety gates before release

- Verify every wheel tag is `android_24_arm64_v8a` for this device.
- Inspect shared-library dependencies and RPATH; reject wheels linked against glibc.
- Smoke-test imports in a clean Termux environment.
- Run targeted application tests and a local server health check on the phone.
- Do not publish a GitHub Release or change repository visibility without the user's consent.


## Initial pydantic-core-only workflow (superseded)

The first pydantic-core-only workflow was used for the initial successful wheel build. It has now been replaced by a single combined wheelhouse workflow at `.github/workflows/build-termux-wheelhouse.yml`; the historical run and device test below remain valid.

- Builds only `arm64-v8a` for the target phone.
- Pins Pydantic source tag `v2.14.3` to commit
  `ea492e04654ab7f7a1f9287ea912419452ead4dd`; its
  `pydantic-core/Cargo.toml` was checked and declares exactly `2.50.4`.
- Uses CPython `3.14` ABI, Android API 24, NDK r26d, Rust Android target,
  and Maturin 1.15.0.
- Uses the real Termux `python` .deb and `libpython3.14.so` from the
  Termux package pool. At preparation time, the latest aarch64 package
  listed there is `3.14.10-2`, matching the phone's CPython patch version.
- Preserves the Android build helper's MIT license and source attribution.
  Vendored helper source: Eutalix/android-pydantic-core commit
  `2c43349342a35fa7cbef38d4dd04c3ff06b88cb8`.
- Runs the helper's unit tests, checks the wheel filename and metadata,
  verifies ELF dependencies/RPATH, writes SHA-256, and uploads a 7-day
  workflow artifact. The original artifact had a 7-day retention period.

This initial workflow did not publish a release or modify the upstream repository. The pydantic-core wheel was later installed into a temporary test directory on the phone and passed its import/validator smoke test.

Local checks completed: vendored Python files pass `compileall`; the exact
upstream source tag/version and current Termux Python package version were
verified. The CLI test could not be run on the phone because its isolated
Python environment does not have the helper's `packaging` dependency;
the workflow installs helper dependencies in its own CI environment.
No build was run locally.


## Local validation of the prepared workflow

- Parsed the workflow YAML successfully: one job, 12 steps, manual dispatch only.
- Ran the vendored helper test suite in a temporary `uv` environment: **61 passed**.
- Verified the helper CLI loads and exposes the expected `build` command.
- Python source files pass `compileall`.
- The temporary validation environment did not install anything into the project's runtime or the system Python environment.


## First CI build and on-device smoke test

- GitHub Actions run: [47407132732](https://github.com/mymymydevproject/free-claude-code-termux/actions/runs/47407132732) — completed successfully.
- Produced wheel: `pydantic_core-2.50.4-cp314-cp314-android_24_arm64_v8a.whl`.
- Termux Python package used: `3.14.10-2`.
- Wheel size: 2,155,351 bytes.
- SHA-256: `1f33ec82d789542c5a517080c850ead7f30ae64e0a332c331ca04e777f310246`.
- Downloaded the artifact to the phone and verified its checksum.
- Installed the wheel with `pip --target` into a temporary test directory, not into the active Termux environment.
- On the phone's Python `3.14.10`, imported `pydantic_core` version `2.50.4`, created a native `SchemaValidator`, and verified that it converts the input string `"42"` to integer `42`.
- Result: native Android extension import and basic validator smoke test both passed.

This validates the wheel on the target device. It does not yet mean the complete Free Claude Code dependency set is installed or that the application is fully running.


## Unified Termux wheelhouse implementation (prepared, CI not yet run)

The current branch now contains a single workflow,
`.github/workflows/build-termux-wheelhouse.yml`, which builds the Android runtime
set together and uploads one 30-day Actions artifact. It is designed for
CPython 3.14.10 / Android API 24 / ARM64.

### Dependency strategy

- Build together in the same Actions job: `pydantic-core==2.50.4`,
  `jiter==0.16.0`, and `audioop-lts==0.2.2`.
- Download Android-compatible or pure-Python wheels for the remaining runtime
  dependencies; do not compile them on the phone.
- Reuse Termux packages `python-cryptography`, `python-rpds-py`, and their
  `cffi` dependency through a venv created with `--system-site-packages`.
- On Android, use base FastAPI rather than `[standard]`; omit `fastar` and the
  CLI/cloud extras. Keep `tiktoken` off Android because token estimation has an
  approximate fallback.
- Keep NVIDIA Riva/gRPC voice support out of the Android runtime profile;
  other platforms retain those dependencies. Discord remains in the Termux
  profile because `audioop-lts` is built as an Android abi3 wheel.

### Installer and Copilot OAuth

`scripts/termux/install.sh` downloads the matching successful Actions artifact
using the authenticated GitHub CLI, checks commit identity and SHA-256 sums,
installs into a versioned virtual environment, and only then updates the
`current` symlink and command wrappers. It does not compile dependencies on
the device.

The FCC already implements GitHub Copilot device-code OAuth using the official
Copilot SDK and pinned CLI version `1.0.83`. The Termux installer installs the
official `@github/copilot-linux-arm64` package and wraps its glibc executable
with `glibc-runner`, then verifies the exact CLI version. A glibc-runner HTTPS
smoke test to GitHub returned HTTP 200 on the target phone. The actual Copilot
CLI binary and full device-code OAuth flow have not yet been tested on-device.

### Remaining validation gates

1. Run the unified GitHub Actions workflow and resolve any cross-build or
   wheel-download issues.
2. Download the resulting artifact on the phone and run the installer.
3. Verify `fcc-doctor`, imports for the core server/Discord/Copilot SDK, and a
   local HTTP health check.
4. Complete the GitHub Copilot device-code flow from the FCC Admin UI and verify
   model discovery plus one harmless test request.

No GitHub Release has been created, and the upstream repository has not been
modified.
