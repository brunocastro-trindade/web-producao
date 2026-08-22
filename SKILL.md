---
name: web-producao
description: Padrão de engenharia para construir e revisar landing pages, sites e web apps prontos para produção — separação de camadas sem secret no client, RLS no banco, auth e permissão explícitas, Git com branches de front/back e ambientes dev/prod, integrações com APIs externas, deploy com variáveis de ambiente e domínio, rate limiting, cache, plano de escala e error tracking. Use sempre que o usuário pedir para criar, montar, revisar, auditar ou publicar uma landing page, site institucional, SaaS ou web app — inclusive quando ele só disser "monta uma landing", "cria o front disso", "sobe no Vercel", "conecta com o Supabase", "faz um formulário de lead" ou "revisa antes de subir". Também use antes de qualquer deploy, migration ou revisão de segurança de projeto web.
---

# Web em produção

Landing page e web app morrem pelos mesmos motivos: chave de API no bundle, tabela sem RLS, deploy manual sem rollback, e nenhum jeito de saber que quebrou. Esta skill é a régua para não repetir isso.

Ela tem duas funções:

- **Construir** — decidir arquitetura, branches e ambientes *antes* de escrever a primeira linha.
- **Auditar** — passar um projeto existente pelos 10 portões e listar o que falta com correção concreta.

Stack de referência: React/Vite + TypeScript, Supabase (Postgres + Auth + Edge Functions), Vercel, GitHub Actions. Os princípios valem para qualquer stack; onde a stack muda, adapte o mecanismo, não a regra.

---

## Passo 0 — Classificar o projeto antes de aplicar as regras

Regra de produção aplicada fora de hora vira burocracia. Um HTML estático não precisa de RLS nem de load balancer. Classifique primeiro e diga ao usuário em qual tier o projeto caiu.

| Tier | O que é | Exemplo |
|---|---|---|
| **T0** | Estático, sem dado de usuário | Landing de campanha só com WhatsApp e pixel |
| **T1** | Captura dado, sem login | Landing com formulário de lead gravando no banco |
| **T2** | Tem login e dado por usuário | SaaS, dashboard de cliente, CRM |
| **T3** | Multi-tenant, cobrança, uso pesado de IA/API paga | Produto com Stripe, créditos, workers |

Portões aplicáveis por tier:

| # | Portão | T0 | T1 | T2 | T3 |
|---|---|---|---|---|---|
| 1 | Camadas e secrets | ✅ | ✅ | ✅ | ✅ |
| 2 | Dados e RLS | — | ✅ | ✅ | ✅ |
| 3 | Auth e permissão | — | — | ✅ | ✅ |
| 4 | Git, branches, rollback | ✅ | ✅ | ✅ | ✅ |
| 5 | Integrações externas | ⚪ | ✅ | ✅ | ✅ |
| 6 | Deploy, env, domínio | ✅ | ✅ | ✅ | ✅ |
| 7 | Segurança e rate limiting | ⚪ | ✅ | ✅ | ✅ |
| 8 | Cache | ⚪ | ⚪ | ✅ | ✅ |
| 9 | Escala | — | — | ⚪ | ✅ |
| 10 | Observabilidade | ⚪ | ✅ | ✅ | ✅ |

✅ obrigatório · ⚪ só se houver o gatilho descrito no portão · — não se aplica

Portão 9 em T0–T2 é **decisão documentada, não implementação**: escreva onde vai estourar primeiro e qual o próximo passo. Não construa fila, worker ou réplica antes de existir carga real.

---

## Os 10 portões

Cada portão tem uma regra dura (não negociável no tier onde é ✅) e um arquivo de referência com o como-fazer. Leia a referência quando for implementar aquele portão — não carregue todas de uma vez.

### 1. Camadas e secrets — `references/camadas-e-secrets.md`

**Regra dura:** nada que o usuário não pode ver pode existir no client. Tudo que vai pro browser é público, minificado ou não.

- Chave que começa com `service_role`, `sk_`, `SECRET`, token de API paga: só em server (Edge Function, route handler, worker). Nunca em `VITE_*` / `NEXT_PUBLIC_*`.
- Front chama **seu** backend; seu backend chama o serviço externo. Terceiro nunca é chamado direto do browser com chave.
- Front não decide regra de negócio crítica (preço, cota, permissão). Ele exibe o resultado; o server decide.
- Sem `.env` versionado. `.env.example` com nomes e sem valores.

### 2. Dados e RLS — `references/dados-e-rls.md`

**Regra dura:** toda tabela com dado de usuário nasce com `ENABLE ROW LEVEL SECURITY` na mesma migration que a cria. RLS ligada sem policy nega tudo — esse é o default correto.

- Uma policy por operação (`select`, `insert`, `update`, `delete`), nomeada pelo que faz.
- Isolamento por `auth.uid()` ou por `tenant_id` derivado do token — nunca por valor que o client manda no body.
- `anon` só enxerga o que é público de verdade. Formulário de lead: `insert` liberado, `select` bloqueado.
- Migrations versionadas em arquivo, aplicadas em dev antes de prod. Nada de alterar schema clicando no painel em produção.

### 3. Auth e permissão — `references/auth-e-permissao.md`

**Regra dura:** permissão é verificada no server a cada requisição. Esconder botão no front é UX, não segurança.

- Papel/plano vive em tabela no banco (ou custom claim assinado), nunca em `localStorage` nem em campo editável pelo próprio usuário.
- Rota protegida no front **e** policy/guard equivalente no back. As duas, sempre.
- Defina explicitamente: quem lê, quem escreve, quem apaga, quem administra. Escreva isso antes de codar.
- Fluxos de borda tratados: sessão expirada, e-mail não confirmado, usuário removido do tenant, token de reset reutilizado.

### 4. Git, branches e rollback — `references/git-e-branches.md`

**Regra dura:** `main` sempre deployável, e existe um comando/botão que volta a versão anterior em minutos.

Estrutura de branches (front e back separados, dev e prod separados):

```
main          → produção        (protegida, só merge via PR)
develop       → staging/preview (integração)
feat/fe-*     → front-end
feat/be-*     → back-end, API, Edge Functions
db/*          → migrations
fix/*         → correção
hotfix/*      → sai de main, volta pra main e develop
```

- Commits em Conventional Commits (`feat:`, `fix:`, `chore:`, `db:`) — o histórico vira changelog e facilita achar o commit que quebrou.
- Migration nunca entra junto com feature grande no mesmo PR. Separada, revisada, reversível.
- Tag de release em `main` (`v0.3.1`) — é o alvo do rollback.

### 5. Integrações com APIs externas — `references/integracoes.md`

**Regra dura:** toda chamada externa tem timeout, tratamento de erro e um caminho definido para quando falhar. Chamada externa sem timeout trava o request inteiro.

- Timeout explícito (5–15s), retry com backoff só em erro transitório (429, 5xx, rede) — nunca em 4xx de validação.
- Idempotência em ação que cobra, cria ou dispara: chave idempotente ou verificação de duplicata antes de gravar.
- Webhook recebido = assinatura validada + resposta rápida + processamento assíncrono.
- Persistir o resultado relevante localmente. Não depender de re-consultar o terceiro para responder tela.
- Toda credencial de terceiro no server, rotacionável, com escopo mínimo.

### 6. Deploy, ambientes e domínio — `references/deploy-e-ambientes.md`

**Regra dura:** o projeto existe em pelo menos dois ambientes isolados, com bancos diferentes, e o deploy sai do Git — não da máquina.

- `develop` → preview/staging com banco de dev. `main` → produção com banco de prod.
- Variáveis de ambiente configuradas por ambiente no host, versionadas apenas como `.env.example`.
- Pipeline mínima no PR: install → typecheck → lint → build. Build quebrado não faz merge.
- Domínio com HTTPS, redirect de www, e headers de segurança básicos configurados.

### 7. Segurança e rate limiting — `references/seguranca-e-rate-limit.md`

**Regra dura:** endpoint que custa dinheiro (IA, e-mail, SMS, scraping) ou grava dado tem rate limit antes de ir ao ar. Um formulário aberto é um convite para conta zerada e serviço derrubado.

- Limite por IP **e** por usuário/tenant; endpoints caros com limite mais apertado que os de leitura.
- Validar todo input no server com schema (zod, pydantic). Client não valida por você.
- CORS restrito aos domínios reais. Nada de `*` com credenciais.
- Nunca devolver stack trace, SQL ou nome de tabela em erro de produção — só mensagem genérica + id de correlação.
- Honeypot ou captcha em formulário público; bot enche banco de lead sujo em uma noite.

### 8. Cache — `references/cache.md`

**Regra dura:** o mesmo cálculo caro não roda duas vezes para a mesma entrada. Defina onde o dado é cacheado e como ele é invalidado — cache sem estratégia de invalidação vira bug de dado velho.

- Estático e imagem: cache longo no CDN com hash no nome do arquivo.
- Resposta de API pública que muda pouco (cotação, catálogo, ranking): cache curto no edge/servidor.
- Resultado de IA ou consulta pesada: cache por hash do input, com TTL. Isso corta custo direto.
- Client: React Query/SWR com `staleTime` pensado, não default cego.
- Invalidação explícita na escrita — quem grava, limpa.

### 9. Escala — `references/escala.md`

**Regra dura:** documentar o gargalo antes de resolver. Escala é decisão consciente, não infra preventiva.

- Escreva: qual endpoint cai primeiro, em qual volume, e qual a próxima medida (índice, fila, cache, réplica, worker).
- Índice em toda coluna usada em `where`/`join` de tabela que cresce — isso sim é barato e vale desde o dia um.
- Trabalho longo (>3s, geração de PDF/IA/importação) sai do request e vira job assíncrono com status.
- Load balancer / réplica / autoscaling só entram quando a métrica mostrar necessidade.

### 10. Observabilidade — `references/observabilidade.md`

**Regra dura:** erro em produção chega até você sem o cliente precisar avisar.

- Error tracking (Sentry ou equivalente) no front e no back, com ambiente e release marcados.
- Log estruturado no server com id de correlação; nunca logar token, senha ou dado pessoal completo.
- Uptime check no domínio de produção com alerta.
- Métrica de negócio mínima: conversão do formulário, custo de API por dia, taxa de erro por endpoint.
- Alerta com destino real (e-mail/Telegram/Slack) — alerta que ninguém lê não existe.

---

## Ordem de execução ao construir do zero

Fazer na ordem errada gera retrabalho: subir UI bonita sobre schema sem RLS custa refazer tudo depois.

1. Classificar tier e escrever o modelo de dados + quem acessa o quê.
2. Criar repo, branches (`main`, `develop`), proteção de `main`, `.env.example`, `.gitignore`.
3. Criar projetos de dev e prod no banco/host. Migrations com RLS desde a primeira.
4. Auth e permissões, com um usuário de teste por papel.
5. Backend/API: endpoints com validação, rate limit e timeout nas integrações.
6. Front consumindo o backend — sem chave, sem regra de negócio crítica.
7. Deploy de `develop` em staging, testar com dados reais de dev.
8. Error tracking, uptime, cache onde dói.
9. Tag, merge em `main`, deploy de produção, checklist de go-live.

Ao **auditar** um projeto existente, inverta: rode primeiro o script de auditoria, depois vá dos portões 1, 2, 3 e 7 (os que causam dano irreversível) para os demais.

---

## Ferramentas incluídas

- `scripts/audit.sh` — varre o repositório procurando secret exposta em código client, `.env` versionado, CORS aberto, tabela sem RLS nas migrations, ausência de error tracking. Rode antes de qualquer deploy: `bash scripts/audit.sh /caminho/do/projeto`.
- `assets/checklist-go-live.md` — checklist final para marcar antes de apontar o domínio.
- `assets/templates/` — `env.example`, `gitignore`, `ci.yml` prontos para copiar. Snippets de RLS, rate limit e Sentry ficam nas referências dos portões 2, 7 e 10.

---

## Como reportar ao usuário

Ao auditar ou entregar, use este formato — ele mostra risco e correção, não só diagnóstico:

```
Tier: T2 (app com login)

🔴 Bloqueia deploy
- [Portão 2] Tabela `leads` sem RLS → qualquer anon key lê a base inteira.
  Correção: alter table leads enable row level security; + policy de select por auth.uid().

🟡 Corrigir nesta semana
- [Portão 7] `/api/gerar-copy` sem rate limit → custo de API aberto a abuso.
  Correção: limite de 10 req/min por usuário.

🟢 Consciente e aceito
- [Portão 9] Sem fila. Gargalo esperado: geração de PDF acima de ~50 req/min.
```

Não invente achado para preencher lista. Se um portão está OK, diga que está OK em uma linha e siga.

## Anti-padrões que aparecem sempre

- `VITE_SUPABASE_SERVICE_ROLE_KEY` — a chave de serviço no client anula toda a segurança do banco de uma vez.
- Tabela criada pelo painel sem RLS "para testar" e que nunca mais foi revisada.
- Um único projeto de banco servindo dev e prod.
- `main` recebendo push direto, sem PR e sem tag — impossível saber o que está no ar.
- Endpoint de IA sem limite: uma madrugada de abuso vira fatura de quatro dígitos.
- Deploy que funciona porque alguém rodou um comando na própria máquina.
