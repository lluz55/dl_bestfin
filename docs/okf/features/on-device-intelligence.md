---
type: Feature
title: Inteligência On-device sem LLM
description: Categoria por palavras, favorecidos parecidos, recorrências, duplicatas, anomalias e insights por template, tudo em Dart puro e sem modelo de linguagem.
tags: [ia, on-device, categorizacao, recorrencia, anomalias, insights]
timestamp: 2026-11-11T00:00:00Z
---

## Responsabilidade

Sugestões e alertas calculados no aparelho a partir do histórico do usuário,
sem LLM e sem rede (task 83). O LLM de [[llm]] continua opcional e independente.

## Serviços

| Serviço | Arquivo | Regra |
|---|---|---|
| Tokenização | `transactions/domain/usecases/tokenize_description.dart` | minúsculas, sem acento, sem números |
| Categoria por palavras | `predict_category_by_tokens.dart`, `category_token_model.dart` | Naive Bayes, meia-vida 30 d, Laplace, limiar 0,60, ≥3 transações |
| Categoria (4 sinais) | `predict_category.dart` | assinatura pública intacta; combina o sinal de palavras com os anteriores |
| Favorecidos parecidos | `find_similar_entities.dart` | Dice de trigramas, ≥0,85 / 0,70 |
| Duplicatas | `find_possible_duplicates.dart` | aviso no formulário e no lançamento rápido |
| Recorrências | `recurring/domain/usecases/discover_recurring.dart` | sugestão com dispensa em SharedPreferences |
| Anomalias | `dashboard/domain/detect_spending_anomalies.dart` | MAD por categoria |
| Insights | `dashboard/domain/insight_nlg_service.dart` | templates (absorve a task 27) |

## Diagnóstico

`bestfin debug category-backtest [--db caminho]` mede o acerto do sinal de
palavras no banco real, imprimindo só agregados. Meta: ≥80%.

## Providers

Manuais (`Provider`), como os vizinhos: `riverpod_generator` está só em
`dependency_overrides`, então `@riverpod` não gera código neste projeto.
