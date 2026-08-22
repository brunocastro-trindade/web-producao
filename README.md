# web-producao

Skill de engenharia para construir e revisar **landing pages, sites e web apps prontos para produção**.

Landing page e SaaS morrem pelos mesmos motivos: chave de API no bundle, tabela sem RLS, deploy manual sem rollback e nenhum jeito de saber que quebrou. Esta skill é a régua para não repetir isso — e o script de auditoria é o fusível antes do deploy.

Stack de referência: **React/Vite + TypeScript · Supabase · Vercel · GitHub Actions**. Os princípios valem para qualquer stack.

---

## Instalação

**Claude.ai / Claude Desktop** — baixe o `web-producao.skill` da última [release](../../releases) e clique em *Save skill*.

**Claude Code** — clone dentro da pasta de skills do projeto ou do usuário:

```bash
git clone https://github.com/SEU-USUARIO/web-producao.git ~/.claude/skills/web-producao
```

**Uso avulso do auditor**, sem instalar a skill:

```bash
bash scripts/audit.sh /caminho/do/seu/projeto
```

---

## O que ela faz

### Passo 0 — Classifica antes de exigir

Regra de produção aplicada fora de hora vira burocracia. O projeto cai em um tier e só os portões daquele tier valem:

| Tier | O que é |
|---|---|
| **T0** | Estático, sem dado de usuário |
| **T1** | Captura dado, sem login |
| **T2** | Tem login e dado por usuário |
| **T3** | Multi-tenant, cobrança, uso pesado de API paga |

Uma landing de campanha não recebe RLS nem plano de load balancing. Um SaaS multi-tenant recebe tudo.

### Os 10 portões

| # | Portão | Regra dura |
|---|---|---|
| 1 | [Camadas e secrets](references/camadas-e-secrets.md) | Nada que o usuário não pode ver existe no client |
| 2 | [Dados e RLS](references/dados-e-rls.md) | RLS na mesma migration que cria a tabela |
| 3 | [Auth e permissão](references/auth-e-permissao.md) | Permissão verificada no server a cada request |
| 4 | [Git e branches](references/git-e-branches.md) | `main` sempre deployável, rollback em minutos |
| 5 | [Integrações](references/integracoes.md) | Timeout, retry e caminho de falha em toda chamada externa |
| 6 | [Deploy e ambientes](references/deploy-e-ambientes.md) | Dois ambientes, bancos separados, deploy saindo do Git |
| 7 | [Segurança e rate limit](references/seguranca-e-rate-limit.md) | Endpoint que custa dinheiro tem limite antes de ir ao ar |
| 8 | [Cache](references/cache.md) | Cálculo caro não roda duas vezes para a mesma entrada |
| 9 | [Escala](references/escala.md) | Documentar o gargalo antes de construir infra |
| 10 | [Observabilidade](references/observabilidade.md) | O erro chega até você antes da reclamação |

---

## Estrutura

```
web-producao/
├── SKILL.md                      # workflow, tiers e as 10 regras duras
├── references/                   # como-fazer de cada portão (lidos sob demanda)
├── scripts/audit.sh              # varredura pré-deploy
└── assets/
    ├── checklist-go-live.md
    └── templates/                # env.example, gitignore, ci.yml
```

---

## O auditor

`scripts/audit.sh` varre o repositório procurando o que costuma passar despercebido:

- `service_role` / `sk_live` / `sk-ant` no código do client
- variável sensível exposta por prefixo público (`VITE_*SECRET*`)
- `.env` versionado
- `create table` sem `enable row level security` nas migrations
- CORS com `*`
- ausência de rate limiting e de error tracking
- `main` sem branch de integração, sem tag, `.gitignore` sem `.env`

Sai com código **1** se houver crítico — dá para plugar em pre-push hook ou no CI:

```yaml
- name: Auditoria de produção
  run: bash scripts/audit.sh .
```

Falso positivo é esperado. É varredura de superfície, não substitui revisão.

---

## Branches deste repositório

```
main       produção da skill · tag por versão
develop    integração
```

## Licença

MIT — veja [LICENSE](LICENSE).
