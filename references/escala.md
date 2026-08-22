# Portão 9 — Escala

## Princípio

Escala é a única regra desta skill que costuma ser aplicada cedo demais. Fila, worker, réplica e autoscaling adicionam superfície de falha e custo fixo. A entrega esperada aqui, na maioria dos projetos, é **um documento de meia página**, não infraestrutura.

O que não é prematuro: índice no banco e trabalho longo fora do request. Esses dois valem desde o primeiro dia porque corrigi-los depois custa muito mais.

## O documento de gargalo

Escreva no README ou em `docs/escala.md`:

```markdown
## Gargalos previstos

| # | Onde | Quebra em ~ | Sintoma | Próxima medida |
|---|---|---|---|---|
| 1 | POST /api/analisar (chamada de IA, 8s) | ~20 simultâneas | timeout do gateway | fila + status assíncrono |
| 2 | GET /leads (sem paginação) | ~5k linhas | tela lenta, memória | paginação por cursor + índice |
| 3 | Cota da API externa | 500 req/dia | 429 em cascata | cache por hash + teto por usuário |

Volume atual: ~40 análises/dia, 3 clientes.
Revisar quando: 10x o volume atual ou primeiro incidente de timeout.
```

Isso responde a pergunta certa — "onde estoura primeiro e o que faço então" — sem construir nada.

## Barato e vale sempre

**Índices.** Toda coluna em `where`, `join`, `order by` de tabela que cresce. Inclusive as usadas dentro de policies de RLS, que rodam em toda query.

```sql
create index leads_tenant_created_idx on public.leads (tenant_id, created_at desc);
```

Confirme com `explain analyze`: `Seq Scan` em tabela grande é o sinal.

**Paginação.** Nunca `select *` sem limite em tabela que cresce. Cursor (`where created_at < $1 limit 50`) escala melhor que `offset`, que fica lento em páginas altas.

**Payload enxuto.** Selecione colunas, não `*`. Não devolva 200 campos para uma lista que mostra 4.

**N+1.** Uma query com `join`/`select` aninhado em vez de um loop de queries. É a causa mais comum de "o dashboard demora 8 segundos".

## Trabalho longo sai do request

Regra: acima de ~3 s, vira job. Geração de PDF, análise de IA em lote, importação de CSV, envio de e-mail em massa.

```
POST /api/relatorio  → grava job (status: pendente) → 202 { jobId }
worker               → processa → status: pronto, resultado
GET  /api/job/:id    → client faz polling ou escuta realtime
```

Isso resolve timeout de gateway, permite retry sem refazer o pedido, e dá feedback de progresso ao usuário — melhor UX além de melhor arquitetura.

## Sinais reais de que chegou a hora

Só implemente a próxima camada quando houver **métrica**, não pressentimento:

| Sinal | Medida |
|---|---|
| p95 de latência subindo consistentemente | otimizar query, cache |
| Pool de conexões esgotado | connection pooler (PgBouncer/Supavisor) |
| CPU do banco alta com queries curtas | índice, réplica de leitura |
| Timeout em endpoint longo | fila + worker |
| Um cliente grande degradando os outros | limite por tenant, isolamento |
| Tráfego global com latência ruim | edge/CDN, região adicional |

Load balancer entra quando você tem mais de uma instância por necessidade medida — em plataforma serverless (Vercel, Supabase, Cloudflare) isso já é feito por você, e adicionar orquestração própria só piora.

## Custo escala junto

Em produto com IA, o gargalo financeiro chega antes do técnico. Acompanhe custo por usuário ativo e por operação. Se uma análise custa R$ 0,40 e o plano é R$ 49/mês, 130 análises no mês zeram a margem — isso é decisão de produto, e o cache (portão 8) é o que segura.

## Checklist do portão

- [ ] Documento de gargalos escrito e datado
- [ ] Índices nas colunas de filtro, join e RLS
- [ ] Paginação em toda listagem que cresce
- [ ] Sem N+1 nos caminhos principais
- [ ] Trabalho >3 s em job assíncrono
- [ ] Custo por operação conhecido em features pagas
- [ ] Nenhuma infra de escala construída sem métrica que justifique
