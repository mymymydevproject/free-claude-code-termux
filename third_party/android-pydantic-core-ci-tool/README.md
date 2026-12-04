# Android build tooling reference

This directory vendors the build helper from
[Eutalix/android-pydantic-core](https://github.com/Eutalix/android-pydantic-core)
at commit `2c43349342a35fa7cbef38d4dd04c3ff06b88cb8`.

The helper is used to cross-compile `pydantic-core` for Termux/Android:
- obtains the real Termux `python` package and `libpython3.14.so`;
- generates the Android CPython sysconfig data needed by PyO3;
- cross-compiles with the Android NDK and Rust target;
- patches and verifies the extension RPATH and ELF dependencies;
- retags the wheel with the PEP 738 Android platform tag.

The upstream helper is MIT-licensed. Its license is preserved in this directory.
The application repository own license remains AGPL-3.0-only; this vendored
build helper is a separate third-party component.

The workflow currently builds this exact pinned pair:
- Pydantic source tag: `v2.14.3` (commit `ea492e04654ab7f7a1f9287ea912419452ead4dd`)
- `pydantic-core`: `2.50.4`
- Termux CPython ABI: `cp314`
- Android ABI: `arm64-v8a`, minimum API 24

Do not treat a successful Linux-hosted cross-build as proof that the wheel works
on the phone. The resulting artifact must still be installed and smoke-tested
inside the target Termux environment before it is used by the application.
