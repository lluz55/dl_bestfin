# Tarefa 19 — Sync Multi-Dispositivo e Colaboração

**Fase:** 4 — AI & Sync
**Prioridade:** 🔵 Futura
**Pré-requisitos:** Todas as tarefas anteriores

Descrição: Implementar sincronização entre dispositivos e funcionalidades de colaboração para casais/famílias.

Subtarefas:
- [x] **Sync multi-dispositivo:** (entregue via Nostr serverless E2E — tarefas 24, 57, 61, 63, 64, 80; sync de attachments não coberto)
  - Escolher backend: Firebase, Supabase, ou self-hosted
  - Implementar autenticação (email/senha, Google, Apple)
  - Implementar sync incremental do Drift database
  - Resolver conflitos (last-write-wins ou merge strategies)
  - Sync de attachments (comprovantes/fotos)
  - Funcionar offline-first com queue de sync
- [ ] **Colaboração:**
  - Contas compartilhadas entre parceiros
  - Permissões: visualizar, editar, admin
  - Notificações: "Parceiro adicionou despesa de R$X"
  - Dashboard consolidado (individual + casal)
  - Objetivos compartilhados

Aceitação:
- Sync funcional entre 2+ dispositivos
- Offline-first com resolução de conflitos
- Colaboração: contas compartilhadas funcionais
- Dados sincronizados em < 5 segundos

---

## Spike de colaboração (2026-12-10)

Levantamento feito **antes** de comprometer a tarefa, a partir do código atual
(`lib/features/sync/`) e de [docs/okf/features/sync.md](../okf/features/sync.md).
Objetivo: saber quanto custa "contas compartilhadas com permissões" na
arquitetura de sync que já existe.

### O que a arquitetura atual permite e o que não permite

| Ponto | Hoje | Impacto na colaboração |
|---|---|---|
| Identidade | A raiz (`nsec1…`/mnemônico) **é** a identidade: deriva pubkey Nostr + masterKey | Quem tem a raiz tem tudo. Não existe "usuário" separado de "dispositivo" |
| Pull | `query kind:30078 authors:[nossa pubkey]` — só eventos do próprio autor | Para colaborar é obrigatório consultar **vários** autores |
| Cifra | AES-256-GCM com a masterKey, `d`-tag = `entityId` | Evento de outro autor só é legível com a **mesma** masterKey |
| Conflitos | Last-write-wins por `updated_at` no merger | Dois membros editando a mesma transação: o mais recente vence, sem aviso |
| Permissões | Não existem; toda escrita local vai para a fila e é publicada | Qualquer membro com a chave pode escrever qualquer coisa |
| Attachments | Não sincronizados (comprovantes/fotos ficam locais) | "Comprovante da despesa compartilhada" continua sem sync |
| Auditoria | Não há campo de autoria por registro | "Quem lançou isso?" não tem resposta |

Consequência: **permissões nunca são aplicadas pelo relay** (ele só vê blobs
cifrados). Qualquer ACL é convenção do cliente — um membro com a chave pode
ignorar a UI e publicar o que quiser. Isso precisa estar explícito no produto:
colaboração aqui é *cooperativa*, não *segura contra membro malicioso*.

### Opções

**A — Raiz compartilhada (o "household" que já existe).** Os dois parceiros
importam a mesma raiz; tudo é sincronizado como hoje. Custo quase zero: a tela
`household_screen.dart` e o `household_repository` já existem.

- ✅ Entrega imediata de "contas compartilhadas", "dashboard consolidado" e
  "objetivos compartilhados" — basta tratar a base como única e filtrar por
  membro na UI.
- ❌ Sem permissões (todo mundo é admin), sem revogação (revogar = trocar a
  raiz e republicar tudo), sem autoria por registro, sem "parceiro adicionou
  despesa" (a notificação vira "alguém adicionou").
- ⚠️ Mistura as finanças individuais dos dois: o filtro "individual vs casal"
  precisa de um campo novo (`owner`/`visibility`) em contas e transações.

**B — Identidade por membro + chave de grupo.** Cada membro mantém a própria
raiz; um evento de "household" (kind 30078, autor = owner) lista os membros e
uma **groupKey** embrulhada por membro (ECDH/NIP-44). Entidades compartilhadas
são cifradas com a groupKey e levam `owner_pubkey` + `acl`.

- ✅ Permissões reais na UI (visualizar/editar/admin), revogação por rotação de
  groupKey, autoria por registro, notificação "parceiro adicionou despesa".
- ❌ Custo alto: pull multi-autor, novo esquema de cifra, migração de schema
  (`acl`, `owner`), rotação de chave com republicação, e a UI de convite/
  revogação. Estimativa: **3–5 semanas** para o núcleo, sem attachments.
- ⚠️ Sem attachments, o compartilhamento de comprovantes continua pendente.

**C — Somente leitura para o parceiro.** O parceiro importa a raiz do owner e
o app dele marca a base como somente leitura. Custo baixo (uma flag + bloqueio
de escrita na fila de sync).

- ✅ Dá "visualizar" e "dashboard consolidado" sem risco de escrita.
- ❌ Não atende "editar" nem "parceiro adicionou despesa".

### Recomendação

1. **Fase 1 (barata, 1–2 dias):** Opção A + campo de visibilidade. Entrega
   contas/objetivos compartilhados e dashboard consolidado, com a limitação
   explícita de "sem permissões". Resolve 3 dos 5 subitens da tarefa.
2. **Fase 2 (só se houver demanda real):** Opção B para permissões e autoria.
   Exige antes decidir o modelo de chave de grupo e medir o custo de
   republicação na rotação.
3. **Attachments** (comprovantes) merecem tarefa própria em qualquer opção:
   armazenamento, limite de tamanho e sync de binário via relay não cabem aqui.

### O que medir antes de comprometer a Fase 2

- Quantas entidades precisam de `acl` (contas, transações, metas, cartões,
  orçamentos?) e se a herança pai/filho de categoria sobrevive ao filtro.
- Tempo de pull com 2+ autores e ~10k eventos por autor (paginação + relays).
- Comportamento do LWW quando os dois editam a mesma transação offline:
  hoje o perdedor simplesmente some — precisa de UI de conflito ou de merge
  por campo.
- Como o `syncd` headless (NixOS) se comporta com múltiplas identidades no
  mesmo host — hoje ele assume uma identidade por máquina.

### Verificação pendente da parte de sync

- [ ] Confirmar com dois dispositivos reais que a base compartilhada (Opção A)
      converge sem lock permanente com GUI + TUI abertas (fecha também a
      tarefa 57).

