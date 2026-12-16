<div align="center">

<h1>
  <picture>
    <source media="(prefers-color-scheme: light)" srcset="assets/free-claude-code-wordmark-light.svg">
    <img src="assets/free-claude-code-wordmark-dark.svg" alt="Free Claude Code" width="610">
  </picture>
</h1>

**Free Claude Code nativo no Termux / Android ARM64.**

[![License: AGPL v3](https://img.shields.io/badge/License-AGPL_v3-2e7d32.svg?style=for-the-badge)](LICENSE)
[![Python 3.14](https://img.shields.io/badge/python-3.14-3776ab.svg?style=for-the-badge&logo=python&logoColor=white)](https://www.python.org/downloads/)
[![Platform: Android ARM64](https://img.shields.io/badge/platform-Android%20ARM64-3ddc84.svg?style=for-the-badge&logo=android&logoColor=white)](https://termux.dev/)

[English](README.md) · **Português (Brasil)**

</div>

<p align="center">
  <em>Projeto open-source independente. Sem afiliação ou endosso da Anthropic. Claude e Claude Code são marcas da Anthropic.</em>
</p>

> [!NOTE]
> Esse port foi inteiramente vibe-coded!!!!!!!!!! Codei ele porque o FCC não tinha port
> pra Android e eu tava precisando — mas se você tiver qualquer problema ou bug,
> [abre uma issue](https://github.com/mymymydevproject/free-claude-code-termux/issues).

> [!IMPORTANT]
> O FCC é um roteador de modelos: pra codar de verdade, tu precisa de um agente
> de código de verdade no aparelho — [Claude Code](https://github.com/ferrumclaudepilgrim/claude-code-android),
> [OpenCode](https://github.com/GeneralKaos666/opencode-android), Codex (`pkg install codex`)
> e cia. No Android, dá preferência pros agentes que têm port pra Android.
>
> <sub>Esses repos são só sugestões — qualquer port deve funcionar.</sub>

Esse repo é o port pro Termux do [Free Claude Code](https://github.com/Alishahryar1/free-claude-code), sincronizado automático com o upstream a cada 12 h. O celular só instala wheel pronta: as dependências nativas (pydantic-core, jiter, audioop-lts) são compiladas no CI pra `android_24_arm64_v8a` / CPython 3.14. Nada compila no aparelho.

## O que precisa

- Termux pelo [F-Droid](https://f-droid.org/packages/com.termux/) ou [GitHub](https://github.com/termux/termux-app) — o da Play Store tá congelado
- Aparelho Android ARM64, Android 7+ (API 24)
- CPython **3.14.10** exato — o instalador confere a sua versão do Python antes de baixar qualquer coisa

Sem conta GitHub, token ou `gh`: o repo e as releases são públicos, e um `curl` simples faz tudo.

## Instalar

Um comando só, no Termux:

```sh
curl -fsSL https://raw.githubusercontent.com/mymymydevproject/free-claude-code-termux/termux/scripts/termux/install.sh | sh
```

O instalador é servido direto pro `sh` (não sobra arquivo nenhum no disco), baixa o wheelhouse com checksum verificado da release rolante `termux-wheelhouse-latest`, instala num venv versionado em `~/.fcc/termux/venvs/` e só depois vira o symlink `current` — se a instalação cair no meio, a que já tava lá continua de pé.

## Usar

```sh
fcc-server        # sobe o proxy; abre a URL do Admin que ele imprime no log
fcc-claude        # ou fcc-codex, fcc-opencode, ... (qualquer agente suportado)
```

Adiciona as chaves do provider no **Admin UI → Providers**, escolhe o modelo e clica em **Apply**. Nota de áudio não rola no perfil Termux (sem Riva/gRPC no Android).

## Bot do Telegram

Manda tarefa de código pelo Telegram: o bot repassa tuas mensagens pro FCC e
roda no diretório que você liberar.

1. Cria um bot com o [@BotFather](https://t.me/BotFather) e copia o token dele.
2. Pega teu ID numérico de usuário com o [@userinfobot](https://t.me/userinfobot).
3. No Admin UI, abre **Messaging**, põe **Messaging Platform** em **telegram** e
   preenche o token do bot, teu user ID e um **Allowed Directory** (caminho absoluto).
   O bot ignora todo mundo até o user ID estar preenchido.
4. Clica em **Apply** e reinicia o `fcc-server` se ele pedir.

Comandos no chat: `/stats` (estado da sessão), `/stop` (cancela todo o trabalho —
respondendo uma mensagem específica, cancela só ela) e `/clear` (limpa conversas).

## Atualizar

```sh
fcc-update               # checa no máximo a cada 12 h e instala se tiver coisa nova
fcc-update --check       # só informa (exit 1 = tem update)
fcc-update --update-now  # força a checagem + instalação agora
```

O `fcc-update` segue a release rolante `termux-wheelhouse-latest`, que o CI atualiza a cada build com sucesso — aqui também não precisa de conta GitHub. Ele não reinicia nada sozinho: depois de atualizar, reinicia o `fcc-server`. Release não expira, e a [página de releases](https://github.com/mymymydevproject/free-claude-code-termux/releases) também guarda snapshots versionados (tipo a `v6.19.81a`) como cópias permanentes.

## Desinstalar

Roda o [`scripts/termux/uninstall.sh`](scripts/termux/README.md#uninstall); com `--purge` apaga também o `~/.fcc` (config + dados).

## Pra saber mais

- [Guia do instalador, Copilot OAuth e perfil de dependências](scripts/termux/README.md)
- [Projeto original (upstream)](https://github.com/Alishahryar1/free-claude-code) · [Releases](https://github.com/mymymydevproject/free-claude-code-termux/releases) (assets do wheelhouse)

## Licença

`AGPL-3.0-only`, herdada do upstream. Vê o [LICENSE](LICENSE) pra detalhes.