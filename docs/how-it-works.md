# How the port works (for people who will touch the code)

Informal, practical doc. If you just want to install, read the [README](../README.md). This one is for understanding the port from the inside.

## The idea in one sentence

Upstream FCC is pure Python; the part that "doesn't run on Android" is its **native** dependencies (C/Rust). The whole port exists to make those native deps build on Termux — and then install prebuilt wheels on the phone, compiling nothing.

## Path of a request

```mermaid
flowchart TD
    U[Telegram / Discord / fcc-claude] --> W[fcc-server<br/>FastAPI + uvicorn]
    W --> R[application: routing<br/>sessions, models, fallback]
    R --> P[providers: one adapter<br/>per model backend]
    P -->|HTTP| API[Claude / OpenAI / Gemini<br/>Copilot / etc]
    API -->|streaming response| P
    P --> W
    W --> U
```

`fcc-server` is the heart: a local HTTP server speaking the Anthropic API (and friends). Every client — CLI, Telegram, Discord — is just another front end.

## The build cycle (GitHub Actions → phone)

```mermaid
flowchart TD
    P[git push on termux branch] --> CI[Build Termux wheelhouse workflow]
    CI --> T[gate: unit tests run]
    T --> B[build on ubuntu-24.04:<br/>uv resolves + stack tests run,<br/>pydantic-core, jiter, audioop-lts compiled]
    B --> RH[publish-release job:<br/>deletes and recreates the<br/>termux-wheelhouse-latest release]
    RH --> INST[curl install.sh on the phone:<br/>download wheels, check SHA256SUMS,<br/>create venv, flip the current symlink]
    INST --> RUN[fcc-server / fcc-claude]
```

Golden rule: **the phone never compiles anything**. If a package has no Android ARM64 wheel, it is either built by the workflow, comes from a Termux package, or is left out.

## What each dependency does

### Native (this is why the workflow exists)

| Package | Role in the port |
|---|---|
| `pydantic-core` | Validation/serialization (Rust). Foundation of pydantic, which validates every request/response. Built by the workflow. |
| `jiter` | Fast JSON parser (Rust), used by the OpenAI SDK for streaming. Built by the workflow. |
| `audioop-lts` | Audio processing — only needed if you touch voice (voice doesn't fully work on Termux, see below). |
| `cryptography`, `cffi`, `rpds-py` | Crypto and hashing. Come as **Termux packages** (`pkg install`), not from the wheelhouse — the venv sees them via `--system-site-packages`. |

### Server and HTTP

| Package | Role |
|---|---|
| `fastapi` + `uvicorn` + `starlette` | The local server (`fcc-server`). On Android we use base FastAPI, without upstream's CLI/cloud extras. |
| `httpx` and `httpx2` | Two HTTP clients on purpose: FCC keeps both because each provider/SDK uses one. `httpx2` is the new fork the OpenAI SDK moved to. |
| `aiohttp` | Used by discord.py and python-telegram-bot. |
| `h11`, `httpcore`, `httpcore2`, `sniffio`, `anyio` | Low layer of the async HTTP stack. |
| `socksio`, `pysocks` | SOCKS proxy support (optional). |

### Providers (the model adapters)

| Package | Role |
|---|---|
| `openai` | Official OpenAI SDK — used for OpenAI, Codex, and many other providers speaking the OpenAI format. |
| `github-copilot-sdk` | GitHub Copilot device-code OAuth. The real CLI runs via glibc-runner (see scripts/termux/README.md). |
| `google-auth` | Vertex/Gemini auth. |
| `tiktoken` | **Left out on Android.** FCC already has an approximate token-count fallback; the wheel doesn't build easily. |

### Bots (Telegram / Discord)

| Package | Role |
|---|---|
| `python-telegram-bot` | Telegram bot (text, commands, uploads). |
| `discord.py` | Discord bot. |

### Config, data, and utilities

| Package | Role |
|---|---|
| `pydantic` | Config and payload validation — on top of native pydantic-core. |
| `jsonschema`, `referencing`, `jsonschema-specifications` | JSON schema validation (tools, configs). |
| `json5`, `tomlkit`, `ruamel-yaml`, `simplejson` | Reading/writing config in several formats. |
| `sqlalchemy` + SQLite | Session/history persistence (`runtime/sqlite_migrations`). |
| `loguru` | Structured logging. |
| `python-dotenv` | `.env` config. |
| `markdown-it-py`, `mdurl` | Markdown rendering (UI/admin). |
| `attrs`, `multidict`, `propcache`, `yarl`, `aiohappyeyeballs`, `aiosignal`, `frozenlist` | Internal deps of aiohttp/telegram/discord. |
| `certifi`, `truststore`, `idna`, `urllib3`, `requests` | CA bundle, DNS, synchronous HTTP. |
| `six`, `python-dateutil`, `pyperclip`, `packaging`, `typing-extensions`, `typing-inspection`, `annotated-types`, `annotated-doc`, `pycparser`, `pyasn1`, `pyasn1-modules`, `click` | Library small print — each pulled in by something else. |

## Voice: why there is none on Termux

Local voice needs Riva/gRPC/torch — all outside the Android profile (`pyproject.toml` marks `sys_platform != 'android'`). Bots accept audio, but local transcription doesn't run on the phone. If you ever want it, the path is a remote STT (e.g. an API), not torch on a phone.

## Copilot: the glibc binary on Android

`@github/copilot-linux-arm64` is a Linux/glibc binary, not Android-native. The installer adds Termux's glibc repo + `glibc-runner` + glibc OpenSSL 3, and creates a `copilot` launcher that points Rustls at Termux's CA bundle (`SSL_CERT_FILE=$PREFIX/etc/tls/cert.pem`) — without it the CLI dies before device-code login. Details in [scripts/termux/README.md](../scripts/termux/README.md).

## Where to touch what

| I want to change... | Go to... |
|---|---|
| New providers / adapters | `src/free_claude_code/providers/` |
| Bots (Telegram/Discord) | `src/free_claude_code/messaging/platforms/` |
| Server / endpoints | `src/free_claude_code/api/` and `runtime/asgi.py` |
| Model routing / fallback | `src/free_claude_code/application/` |
| CLI (`fcc-claude`, launchers) | `src/free_claude_code/cli/` |
| Harnesses (Claude Code, Codex...) | `src/free_claude_code/harnesses/` |
| Port dependencies | `pyproject.toml` + `scripts/termux/export_requirements.py` |
| Install / update | `scripts/termux/install.sh`, `scripts/termux/fcc-update` |
| Wheelhouse build | `.github/workflows/build-termux-wheelhouse.yml` |

## Questions everyone asks

**Why is the wheelhouse a "rolling release"?** Because the `termux-wheelhouse-latest` release is deleted and recreated on every good build, always pointing at the newest commit's wheels. The installer discovers everything through it (`releases/tags/termux-wheelhouse-latest`) — no `gh`, no token, no annoying rate limits.

**Why does the installer refuse old builds?** It compares the build sha with the branch tip: if the build is not an ancestor of the current tip, the release is stale and it asks you to wait for the workflow. That prevents installing a stale wheelhouse unnoticed.

**What is `current`?** A symlink at `~/.fcc/termux/current` pointing to the versioned venv. Updates flip the symlink in one atomic move — if something fails halfway, the previous install stays intact.