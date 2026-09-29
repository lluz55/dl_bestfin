---
type: Task
id: "62"
title: "Abstração System One e integração Jev"
status: done
priority: medium
tags: [ai, jev, system-one, cli, privacy]
timestamp: 2026-09-23T20:18:51Z
---

# Tarefa 62 — Abstração System One e integração Jev

**Fase:** IA & Terminal
**Prioridade:** 🟡 Média
**Pré-requisitos:** [55-cli-tui-transaction-entry](55-cli-tui-transaction-entry.md)
**Relacionado:** `docs/okf/features/llm.md`

## Objetivo

Adicionar decisões tipadas `choice`, `score` e `noul` através do protocolo
`POST /v1/systemone`, sem acoplar domínio ao Jev. Permitir troca futura por
Laya, Von ou outro serviço local/remoto compatível.

## Checklist

- [x] Contrato `SystemOneClient` independente de fornecedor
- [x] Modelos tipados para requests, perguntas e respostas
- [x] Cliente HTTP Jev-compatible com bearer token, timeout e erros tipados
- [x] Configuração e toggle em runtime; chave protegida em secure storage
- [x] Refinamento opcional de tipo e categoria no `bestfin add`
- [x] Fallback determinístico/LLM local quando System One não está configurado
- [x] Limite de confiança; valor, contas e persistência continuam determinísticos
- [x] Testes de serialização HTTP, configuração, respostas e fallback

## Configuração

Na GUI: **Configurações › Decisões por IA**. Switch ativa/desativa uso sem
remover configuração. Endpoint, modelo e toggle ficam em `SharedPreferences`;
chave fica exclusivamente em `flutter_secure_storage` e é resolvida no momento
do request. Ela nunca entra no binário nem aparece em logs.

CLI/headless recebe configuração temporária no ambiente do processo via
`TYPESAFE_API_KEY`, `BESTFIN_SYSTEM_ONE_URL`, `BESTFIN_SYSTEM_ONE_MODEL` e
`BESTFIN_SYSTEM_ONE_API_KEY`; `BESTFIN_SYSTEM_ONE_ENABLED=0` força desativação.
Nada é persistido pelo CLI.

Frase enviada a backend remoto pode conter dado financeiro; ativação exige
entrada explícita da credencial em tempo de execução.

## Validação

- `nix develop -c dart analyze lib/core/intelligence lib/cli/system_one_transaction_refiner.dart test/core/intelligence test/cli/system_one_transaction_refiner_test.dart` — sem issues
- `nix develop -c flutter test --no-pub test/core/intelligence test/cli/system_one_transaction_refiner_test.dart` — 13 testes passando
- `flutter analyze` global permanece com issues preexistentes do repositório
