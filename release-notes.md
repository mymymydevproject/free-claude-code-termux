Free Claude Code **6.19.81a** — build Android/Termux do upstream v6.19.81 (`fd1879d`), com as adaptações Termux do fork.

A versão do pacote é `6.19.81a0` (PEP 440: o sufixo `a` vira pré-release `a0`); a tag é `v6.19.81a`.

## O que entrou (upstream v6.19.80 → v6.19.81)
- Attempts de provider registram o número da API key selecionada (#2710)

## Termux (deste fork)
- Wheelhouse nativa Android ARM64 / CPython 3.14 (pydantic-core e jiter compilados, audioop-lts corrigido)
- **Gate de testes no CI**: o workflow `build-termux-wheelhouse.yml` roda `uv run --locked pytest tests` antes de buildar; suíte vermelha não publica artefato (o fork tinha removido o `tests.yml` do upstream e nada testava o app entre o merge automático e o `fcc-update` do celular)
- `fcc-update` agora compara com o último build **de sucesso** do wheelhouse, não com o tip da branch — commits só de docs ou builds falhos não disparam mais um "update" que reinstala o mesmo build a cada 12 h
- `install.sh` baixa o `fcc-update` do próprio repo na instalação (fonte única: `scripts/termux/fcc-update`); acabou a cópia embutida de 118 linhas e os dois checks de sincronização
- `install.sh` exige que o Python do celular seja **exatamente** o do build (a wheel pinna `requires-python ==3.14.10`); erro claro antes do download em vez de falha críptica do pip no final
- Checagem de frescor do wheelhouse recusa quando a API de compare do GitHub trunca a lista de arquivos (~300)
- Sync automático: issue de conflito deixa de abrir uma nova a cada 12 h enquanto o mesmo conflito persistir
- CI agora busca as tags (`fetch-depth: 0`) para o hatch-vcs embutir a versão certa na wheel
- Gate de testes verde: removido `from __future__ import annotations` dos 14 arquivos do fork (proibido pela política de supressões do próprio repo via `ci.sh`, e redundante no 3.14) e ignorados no gate os 3 testes que contract-testavam o `tests.yml` que o fork deletou

## Instalação
Baixe os assets desta release (ou o artefato do workflow `build-termux-wheelhouse.yml`) e rode `scripts/termux/install.sh`, ou use `fcc-update --update-now` num aparelho já instalado. Verifique com `SHA256SUMS` antes de instalar. Artefatos do Actions expiram em 30 dias — os assets desta release são a cópia permanente.

**Full Changelog (upstream):** https://github.com/Alishahryar1/free-claude-code/compare/v6.19.80...v6.19.81