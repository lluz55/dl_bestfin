---
type: Task
id: "92"
title: "Lote de UX, acessibilidade e consistência (dez/2026)"
description: "Correções rápidas e melhorias de UX levantadas na revisão de dez/2026: atalho morto, estados de erro padronizados, atalho de teclado e resumo de validação no formulário, indicador de split, escala de texto in-app e docs OKF desatualizados."
tags: [ux, acessibilidade, erros, formulário, tema, docs]
timestamp: 2026-12-10T00:00:00Z
status: in_progress
progress: 6/7
---

# Lote de UX, acessibilidade e consistência (dez/2026)

Origem: análise de melhorias de 2026-12-10 (correções rápidas + UX + engenharia).
Escopo escolhido: as "semanas 1, 2 e 4" do plano de priorização.

## Subtarefas

- [x] **Atalho morto** — `AppShortcut.ai` apontava para a rota `/ai`, removida junto
      com o LLM do app (`c3796c3`). Substituído por `AppShortcut.budgets`
      (`/budgets`, que existe). Ids antigos salvos em `SharedPreferences` deixam
      de resolver (`fromId` devolve `null`) e são filtrados.
- [x] **`Breakpoints` documentado** — as constantes são limites (largura mínima de
      cada classe de janela do Material 3), não nomes de classes; por isso
      `isExpanded` começa em `medium` (840). Comentário com a tabela + alias
      `isLarge` para `isWide`.
- [x] **`AppErrorState` compartilhado** (`lib/core/widgets/app_error_state.dart`) —
      mensagem amigável, retry opcional e bloco expansível "Detalhes técnicos"
      com caminhos redigidos (`describeErrorForUser`) e botão de copiar.
      `DashboardError` virou um wrapper dele; ~40 estados de erro ad-hoc
      (`Center(child: Text('Erro: $e'))`) foram trocados pelo widget, com
      `AppErrorState.compact` dentro de cards.
- [x] **Formulário de transação** — `Ctrl+Enter` salva; quando falta algo, o
      rodapé mostra "Falta: valor, categoria…" em vez de apenas desabilitar o
      botão. `_canSave` agora deriva de `_missingFields` (fonte única da
      validação).
- [x] **Indicador de split** (fecha o backlog da tarefa 31) — atributo
      "Dividida em categorias" no `TransactionTile` e selo no
      `StaggeredTransactionList` (`TransactionItem.isSplit`).
- [x] **Escala de texto in-app** — `AppTextScale` (Pequeno 0,9 / Padrão 1,0 /
      Grande 1,15 / Maior 1,3) em Configurações › Aparência, persistida em
      `SharedPreferences` (`text_scale`) e aplicada em `main.dart` por
      `effectiveTextScaler`, que **multiplica** a escala do sistema (limitada a
      0,8–2,5).
- [ ] **Validação** — `nix develop -c flutter analyze` sem erros e
      `nix develop -c flutter test` passando com todas as mudanças acima.

## Fora do escopo (decisões/spikes registrados)

- **Tamanho do APK do OCR** (tarefa 82): opções, recomendação
  (`--split-per-abi` + universal como fallback) e medições pendentes estão na
  §18 da própria tarefa. A decisão é do dono.
- **Colaboração** (tarefa 19): spike com opções A/B/C, recomendação em fases e o
  que medir antes de comprometer está na própria tarefa.
- **Docs OKF desatualizados** (LLM no app, backend Go): corrigidos em
  `docs/okf/index.md`, `features/index.md`, `features/dashboard.md`,
  `features/transactions.md`, `features/categories.md`, `features/reports.md`,
  `domain/category.md` e `architecture/overview.md`.

## Notas

- O `AppErrorState` mostra `Detalhes técnicos` com o tipo e a mensagem do erro e
  até 8 linhas de pilha, sempre com caminhos de arquivo redigidos — não expor
  caminho de banco em log/UI continua valendo (AGENTS.md §2.1).
- `effectiveTextScaler` amostra a escala do sistema em `1.0` e recria como
  linear: perde a não-linearidade do `TextScaler` em tamanhos extremos, mas o
  ganho do usuário é previsível.
