# Como o port funciona (pra quem vai mexer no código)

Doc informal e prática. Se tu quer só instalar, lê o [README](../README.pt-BR.md). Essa aqui é pra quem vai entender o port por dentro.

## A ideia em uma frase

O FCC upstream roda em Python puro; a parte que "não funciona no Android" são as dependências **nativas** (C/Rust). O port inteiro existe pra fazer essas dependências nativas compilarem no Termux — e depois só instalar os wheels prontos no celular, sem compilar nada.

## O caminho de um pedido

```mermaid
flowchart TD
    U[Telegram / Discord / fcc-claude] --> W[fcc-server<br/>FastAPI + uvicorn]
    W --> R[application: roteamento<br/>sessões, modelos, fallback]
    R --> P[providers: 1 adaptador<br/>por backend de modelo]
    P -->|HTTP| API[Claude / OpenAI / Gemini<br/>Copilot / etc]
    API -->|resposta em streaming| P
    P --> W
    W --> U
```

O `fcc-server` é o coração: um servidor HTTP local que fala a API da Anthropic (e afins). Todo cliente — CLI, Telegram, Discord — é só mais um frente de acesso.

## O ciclo de build (GitHub Actions → telefone)

```mermaid
flowchart TD
    P[git push na branch termux] --> CI[workflow Build Termux wheelhouse]
    CI --> T[gate: testes unitários rodam]
    T --> B[build no ubuntu-24.04:<br/>uv resolve + roda testes da stack<br/>compila pydantic-core, jiter, audioop-lts]
    B --> RH[job publish-release:<br/>deleta e recria a release<br/>termux-wheelhouse-latest]
    RH --> INST[curly install.sh no celular:<br/>baixa os wheels, confere SHA256SUMS,<br/>cria venv, aponta o symlink current]
    INST --> RUN[fcc-server / fcc-claude]
```

Regra de ouro: **o celular nunca compila nada**. Se um pacote não tem wheel pro Android ARM64, ele ou é buildado no workflow, ou vem de pacote do Termux, ou não entra.

## O que cada dependência faz

### Nativas (por isso o workflow existe)

| Pacote | Papel no port |
|---|---|
| `pydantic-core` | Validação/serialização (Rust). Base do pydantic, que valida todo request/response. Compilado no workflow. |
| `jiter` | Parser JSON rápido (Rust), usado pelo OpenAI SDK em streaming. Compilado no workflow. |
| `audioop-lts` | Processamento de áudio — só necessário se a tu fores mexer em voz (no Termux voz não funciona de todo, ver abaixo). |
| `cryptography`, `cffi`, `rpds-py` | Crypto e hash. Vêm como **pacote do Termux** (`pkg install`), não do wheelhouse — o venv enxerga via `--system-site-packages`. |

### Servidor e HTTP

| Pacote | Papel |
|---|---|
| `fastapi` + `uvicorn` + `starlette` | O servidor local (`fcc-server`). No Android usamos o FastAPI base, sem os extras de CLI/cloud do upstream. |
| `httpx` e `httpx2` | Dois clientes HTTP de propósito: o FCC mantém os dois porque cada provider/SDK usa um. `httpx2` é o fork novo que o OpenAI SDK passou a usar. |
| `aiohttp` | Usado por discord.py e python-telegram-bot. |
| `h11`, `httpcore`, `httpcore2`, `sniffio`, `anyio` | Camada baixa do stack HTTP assíncrono. |
| `socksio`, `pysocks` | Suporte a proxy SOCKS (opcional). |

### Providers (os adaptadores de modelo)

| Pacote | Papel |
|---|---|
| `openai` | SDK oficial da OpenAI — usado pros providers OpenAI, Codex, e vários outros que falam o formato OpenAI. |
| `github-copilot-sdk` | OAuth device-code do GitHub Copilot. O CLI real roda via glibc-runner (ver scripts/termux/README.md). |
| `google-auth` | Auth do Vertex/Gemini. |
| `tiktoken` | **Fora no Android.** Contagem de tokens approx com fallback já existe no FCC; o wheel não builda fácil. |

### Bots (Telegram / Discord)

| Pacote | Papel |
|---|---|
| `python-telegram-bot` | Bot do Telegram (texto, comandos, uploads). |
| `discord.py` | Bot do Discord. |

### Config, dados e utilidades

| Pacote | Papel |
|---|---|
| `pydantic` | Validação de config e de payloads — em volta do pydantic-core nativo. |
| `jsonschema`, `referencing`, `jsonschema-specifications` | Validação de schemas JSON (tools, configs). |
| `json5`, `tomlkit`, `ruamel-yaml`, `simplejson` | Leitura/escrita de config em vários formatos. |
| `sqlalchemy` + SQLite | Persistência de sessões/histórico (`runtime/sqlite_migrations`). |
| `loguru` | Logging estruturado. |
| `python-dotenv` | `.env` de config. |
| `markdown-it-py`, `mdurl` | Render de markdown (UI/admin). |
| `attrs`, `multidict`, `propcache`, `yarl`, `aiohappyeyeballs`, `aiosignal`, `frozenlist` | Dependências internas de aiohttp/telegram/discord. |
| `certifi`, `truststore`, `idna`, `urllib3`, `requests` | CA bundle, DNS, HTTP síncrono. |
| `six`, `python-dateutil`, `pyperclip`, `packaging`, `typing-extensions`, `typing-inspection`, `annotated-types`, `annotated-doc`, `pycparser`, `pyasn1`, `pyasn1-modules`, `click` | Miudezas de biblioteca — cada uma puxada por outra. |

## Voz: por que não tem no Termux

Voz local pede Riva/gRPC/torch — tudo fora do perfil Android (`pyproject.toml` marca `sys_platform != 'android'`). Os bots aceitam áudio, mas a transcrição local não roda no telefone. Se um dia quiser, o caminho é um STT remoto (ex.: API), não torch no celular.

## Copilot: o binário glibc no Android

O `@github/copilot-linux-arm64` é um binário Linux/glibc, não Android-native. O installer instala o repositório glibc do Termux + `glibc-runner` + OpenSSL 3 do glibc, e cria um launcher `copilot` que aponta o Rustls pro bundle de CA do Termux (`SSL_CERT_FILE=$PREFIX/etc/tls/cert.pem`) — sem isso o CLI morre antes do device-code login. Detalhes em [scripts/termux/README.md](../scripts/termux/README.md).

## Onde mexer em cada coisa

| Quero mexer em... | Vai em... |
|---|---|
| Providers novos / adaptadores | `src/free_claude_code/providers/` |
| Bots (Telegram/Discord) | `src/free_claude_code/messaging/platforms/` |
| Servidor / endpoints | `src/free_claude_code/api/` e `runtime/asgi.py` |
| Rotas de modelo / fallback | `src/free_claude_code/application/` |
| CLI (`fcc-claude`, launchers) | `src/free_claude_code/cli/` |
| Harnesses (Claude Code, Codex...) | `src/free_claude_code/harnesses/` |
| Dependências do port | `pyproject.toml` + `scripts/termux/export_requirements.py` |
| Instalação / update | `scripts/termux/install.sh`, `scripts/termux/fcc-update` |
| Build do wheelhouse | `.github/workflows/build-termux-wheelhouse.yml` |

## Perguntas que todo mundo faz

**Por que o wheelhouse é uma "rolling release"?** Porque a release `termux-wheelhouse-latest` é apagada e recriada a cada build bom, sempre apontando pros wheels do commit mais novo. O installer descobre tudo por ela (`releases/tags/termux-wheelhouse-latest`) — sem `gh`, sem token, sem rate limit chato.

**Por que o installer recusa build velho?** Ele compara o sha do build com o tip da branch: se o build não é ancestro do tip atual, a release está velha e ele pede pra esperar o workflow. Isso evita instalar wheelhouse defasado sem ninguém perceber.

**O que é o `current`?** Um symlink em `~/.fcc/termux/current` pro venv versionado. Update troca o symlink de uma vez (flip atômico) — se algo der errado no meio, o install anterior continua íntegro.