#!/usr/bin/env python3
"""Export the locked runtime dependency set for CPython on Termux/Android."""
from __future__ import annotations

import subprocess
import sys
from pathlib import Path

from packaging.requirements import Requirement
from packaging.markers import default_environment

ROOT = Path(__file__).resolve().parents[2]
SYSTEM_PACKAGES = {"cffi", "cryptography", "rpds-py"}
BUILT_PACKAGES = {"audioop-lts", "jiter", "pydantic-core"}


def main() -> None:
    exported = subprocess.run(
        [
            "uv", "export", "--locked", "--no-dev", "--no-emit-project",
            "--no-hashes", "--format", "requirements-txt",
        ],
        cwd=ROOT,
        check=True,
        capture_output=True,
        text=True,
    ).stdout
    env = default_environment()
    env.update(
        sys_platform="android",
        platform_system="Android",
        platform_machine="aarch64",
        platform_python_implementation="CPython",
        python_version="3.14",
        python_full_version="3.14.10",
    )
    selected: list[tuple[str, str]] = []
    for raw in exported.splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        if raw[:1].isspace():
            continue
        requirement = Requirement(line)
        if requirement.marker and not requirement.marker.evaluate(env):
            continue
        if len(requirement.specifier) != 1:
            raise SystemExit(f"Expected one locked version for {requirement.name}: {line}")
        spec = next(iter(requirement.specifier))
        if spec.operator != "==" or not spec.version:
            raise SystemExit(f"Expected exact lock pin for {requirement.name}: {line}")
        selected.append((requirement.name, spec.version))

    selected.sort(key=lambda item: item[0].lower())
    all_lines = [f"{name}=={version}" for name, version in selected if name.lower() not in SYSTEM_PACKAGES]
    download_lines = [
        f"{name}=={version}"
        for name, version in selected
        if name.lower() not in SYSTEM_PACKAGES | BUILT_PACKAGES
    ]
    (ROOT / "requirements-termux.txt").write_text(
        "# Generated from uv.lock for CPython 3.14.10 / Android arm64.\n"
        "# Native wheels are supplied by the unified GitHub Actions build.\n"
        + "\n".join(all_lines) + "\n"
    )
    (ROOT / "requirements-termux-wheelhouse.txt").write_text(
        "# Binary-only wheels fetched for Android by the unified CI workflow.\n"
        + "\n".join(download_lines) + "\n"
    )
    print(f"Android runtime packages: {len(all_lines)}")
    print(f"PyPI binary-wheel packages: {len(download_lines)}")
    print(f"Termux system packages: {', '.join(sorted(SYSTEM_PACKAGES))}")
    print(f"CI-built native wheels: {', '.join(sorted(BUILT_PACKAGES))}")


if __name__ == "__main__":
    main()
