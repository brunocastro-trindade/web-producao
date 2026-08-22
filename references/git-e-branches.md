# Portão 4 — Git, branches e rollback

## Objetivo

Duas garantias: (1) `main` sempre reflete o que está no ar e é deployável; (2) existe caminho de volta em minutos quando algo quebra.

## Estrutura de branches

```
main                    produção · protegida · só merge por PR · tag a cada release
 └── develop            staging/preview · integração contínua
      ├── feat/fe-hero-novo         front-end
      ├── feat/be-webhook-stripe    back-end / API / Edge Functions
      ├── db/add-tabela-leads       migration isolada
      └── fix/form-mobile           correção
hotfix/pix-quebrado     sai de main → volta pra main E develop
```

Separar `feat/fe-*` de `feat/be-*` não é estética: PR de front e PR de back têm revisores, riscos e testes diferentes. Front quebrado é visual; back quebrado é dado. E permite subir front sem esperar o back e vice-versa.

Migration em branch `db/*` própria, porque é a mudança mais difícil de reverter — merece PR isolado e revisão dedicada.

## Monorepo ou repositórios separados

| | Monorepo | Repos separados |
|---|---|---|
| Quando | Time pequeno, front e back mudam juntos | Times/ciclos independentes, back reusado por vários clients |
| Custo | Pipeline precisa filtrar por path | Sincronizar contrato entre repos |

Para agência e produto solo, monorepo quase sempre vence:

```
projeto/
├── apps/web/          # React + Vite
├── apps/api/          # Edge Functions / worker
├── packages/shared/   # tipos, schemas zod compartilhados
├── supabase/migrations/
└── .github/workflows/
```

O `packages/shared` com os schemas zod é o que impede front e back de divergirem silenciosamente.

## Proteção de `main`

No GitHub → Settings → Branches:

- Require pull request before merging (1 aprovação, ou "require status checks" se você trabalha sozinho)
- Require status checks: `build`, `typecheck`, `lint`
- Require branches to be up to date before merging
- Bloquear force push e deleção

Trabalhando sozinho, a proteção de `main` continua valendo — ela protege você do seu próprio `git push --force` às duas da manhã.

## Commits e tags

```
feat(landing): adiciona seção de prova social
fix(form): corrige validação de telefone no mobile
db: cria tabela leads com RLS
chore(deps): atualiza vite para 6.1
```

Tag em toda release de produção:

```bash
git tag -a v0.4.0 -m "landing + captura de lead"
git push origin v0.4.0
```

A tag é o alvo do rollback e responde "o que exatamente está no ar hoje".

## Rollback — os três níveis

**1. Aplicação (segundos).** No Vercel/Netlify: painel → Deployments → deploy anterior → *Promote to Production*. É o primeiro movimento sempre que a quebra é de código.

**2. Código (minutos).** Reverter o commit sem reescrever histórico:

```bash
git revert <sha>          # cria commit inverso, seguro em branch compartilhada
git push origin main
```

Nunca `git reset --hard` em `main` publicada.

**3. Banco (o difícil).** Migration não tem "promote anterior". Por isso:

- Toda migration tem seu `down` pensado antes de aplicar, mesmo que não versionado.
- Mudança destrutiva vira duas etapas: adicionar coluna nova → migrar dado → só numa release seguinte remover a antiga (*expand and contract*).
- Backup verificado antes de migration em produção — backup não testado é rumor de backup.

## Fluxo diário

```bash
git switch develop && git pull
git switch -c feat/fe-secao-precos

# ... trabalho ...
git add -p && git commit -m "feat(landing): adiciona tabela de preços"
git push -u origin feat/fe-secao-precos
# abre PR para develop → preview automático → revisa na URL de preview
# merge em develop → staging
# quando estável: PR develop → main → tag → produção
```

## Checklist do portão

- [ ] `main` protegida, sem push direto
- [ ] `develop` como integração, com preview automático
- [ ] Branches separadas para front, back e migrations
- [ ] Conventional commits
- [ ] Tag em cada release de produção
- [ ] Rollback de aplicação testado ao menos uma vez
- [ ] Estratégia de reversão de migration definida
- [ ] `.gitignore` cobrindo `.env*`, `node_modules`, `dist`, `.vercel`
