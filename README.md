<div align="center">

<h1>
  <picture>
    <source media="(prefers-color-scheme: light)" srcset="assets/free-claude-code-wordmark-light.svg">
    <img src="assets/free-claude-code-wordmark-dark.svg" alt="Free Claude Code" width="610">
  </picture>
</h1>

**Free Claude Code, native on Termux / Android ARM64.**

[![License: AGPL v3](https://img.shields.io/badge/License-AGPL_v3-2e7d32.svg?style=for-the-badge)](LICENSE)
[![Python 3.14](https://img.shields.io/badge/python-3.14-3776ab.svg?style=for-the-badge&logo=python&logoColor=white)](https://www.python.org/downloads/)
[![Platform: Android ARM64](https://img.shields.io/badge/platform-Android%20ARM64-3ddc84.svg?style=for-the-badge&logo=android&logoColor=white)](https://termux.dev/)

**English** · [Português (Brasil)](README.pt-BR.md)

</div>

<p align="center">
  <em>Independent open-source project. Not affiliated with or endorsed by Anthropic. Claude and Claude Code are trademarks of Anthropic.</em>
</p>

> [!NOTE]
> This port was entirely vibe-coded!!!!!!!!!! I built it because FCC had no Android port
> and I needed one — but if you run into any problem or bug,
> [open an issue](https://github.com/mymymydevproject/free-claude-code-termux/issues).

> [!IMPORTANT]
> FCC is a model router: to actually code, you need a real coding agent on the
> device — [Claude Code](https://github.com/ferrumclaudepilgrim/claude-code-android),
> [OpenCode](https://github.com/GeneralKaos666/opencode-android), Codex (`pkg install codex`),
> and others. On Android, prefer agents that have an Android port.
>
> <sub>Those repos are just suggestions — any port should work.</sub>

This repository is the Termux/Android port of [Free Claude Code](https://github.com/Alishahryar1/free-claude-code), auto-synced with upstream every 12 hours. The phone only installs prebuilt wheels: native dependencies (pydantic-core, jiter, audioop-lts) are compiled in CI for `android_24_arm64_v8a` / CPython 3.14. Nothing is compiled on the device.

## Requirements

- Termux via [F-Droid](https://f-droid.org/packages/com.termux/) or [GitHub](https://github.com/termux/termux-app) — the Play Store build is frozen
- Android ARM64 device, Android 7+ (API 24)
- CPython **3.14.10**, exact match — the installer checks your Python version before downloading anything
- [`gh`](https://cli.github.com/) installed and authenticated once (`gh auth login`): the repository is private, so `gh` fetches both the installer and the wheelhouse artifact

## Install

One command in Termux:

```sh
gh api -H 'Accept: application/vnd.github.raw' 'repos/mymymydevproject/free-claude-code-termux/contents/scripts/termux/install.sh?ref=termux' | sh
```

It downloads the checksum-verified wheelhouse for the current commit, installs into a versioned venv under `~/.fcc/termux/venvs/`, and only then flips the `current` symlink — an interrupted install leaves the previous one working.

## Run

```sh
fcc-server        # starts the proxy; open the Admin URL it prints
fcc-claude        # or fcc-codex, fcc-opencode, ... (any supported agent)
```

Add your provider keys in **Admin UI → Providers**, pick a model, click **Apply**. Voice notes are not available in the Termux profile (no Riva/gRPC on Android).

## Telegram bot

Run coding tasks from Telegram: the bot relays your messages to FCC and runs
them in the directory you allow.

1. Create a bot with [@BotFather](https://t.me/BotFather) and copy its token.
2. Get your numeric user ID from [@userinfobot](https://t.me/userinfobot).
3. In the Admin UI, open **Messaging**, set **Messaging Platform** to **telegram**,
   and enter the bot token, your user ID, and an absolute **Allowed Directory**.
   The bot ignores everyone until the user ID is set.
4. Click **Apply**, and restart `fcc-server` if it asks.

Chat commands: `/stats` (session state), `/stop` (cancel all work — reply to a
single message to cancel just that request), `/clear` (clear conversations).

## Update

```sh
fcc-update               # checks at most every 12 h, installs if newer
fcc-update --check       # report only (exit 1 = update available)
fcc-update --update-now  # force a check + install now
```

`fcc-update` tracks the newest *successful* wheelhouse build, and restarts nothing by itself — after updating, restart `fcc-server`. GitHub Actions artifacts expire after 30 days; the [releases](https://github.com/mymymydevproject/free-claude-code-termux/releases) are the permanent copies. If the newest successful build is older than 30 days, run the **Build Termux wheelhouse** workflow manually (Actions → Run workflow) before updating.

## Uninstall

Run [`scripts/termux/uninstall.sh`](scripts/termux/README.md#uninstall); add `--purge` to also remove `~/.fcc` (config + data).

## More

- [Installer guide, Copilot OAuth, dependency profile](scripts/termux/README.md)
- [Upstream project](https://github.com/Alishahryar1/free-claude-code) · [Releases](https://github.com/mymymydevproject/free-claude-code-termux/releases) (wheelhouse assets)

## License

`AGPL-3.0-only`, inherited from upstream. See [LICENSE](LICENSE) for details.