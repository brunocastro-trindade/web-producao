# Portão 6 — Deploy, ambientes e domínio

## Mapa de ambientes

| Ambiente | Branch | Front | Banco | Domínio | Chaves |
|---|---|---|---|---|---|
| Local | qualquer | `vite dev` | projeto dev | localhost | de teste |
| Preview | `feat/*` (PR) | preview automático | projeto dev | URL efêmera | de teste |
| Staging | `develop` | deploy fixo | projeto dev | `staging.dominio.com` | de teste |
| Produção | `main` | deploy | projeto prod | `dominio.com` | reais |

A regra que não se dobra: **produção tem banco próprio**. Um único projeto servindo os dois significa que um `delete` mal testado apaga dado de cliente.

## Variáveis de ambiente

- Configuradas no host (Vercel/Netlify/Fly), por ambiente, nunca em arquivo versionado.
- `.env.example` no repositório com os nomes e comentários, sem valores.
- Chaves de teste ≠ chaves de produção em todo provedor externo.
- Ao adicionar variável nova: adicionar no `.env.example` no mesmo PR, senão o próximo deploy quebra sem explicação.

Falha de variável ausente deve ser barulhenta e imediata:

```ts
// src/config.ts — falha no boot, não no meio de um fluxo de usuário
function obrigatoria(nome: string): string {
  const v = import.meta.env[nome];
  if (!v) throw new Error(`Variável ausente: ${nome}`);
  return v;
}
export const SUPABASE_URL = obrigatoria("VITE_SUPABASE_URL");
```

## Pipeline mínima

```yaml
# .github/workflows/ci.yml
name: CI
on:
  pull_request:
  push: { branches: [main, develop] }

jobs:
  verificar:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-node@v4
        with: { node-version: 20, cache: npm }
      - run: npm ci
      - run: npm run typecheck
      - run: npm run lint
      - run: npm run build
```

Quatro passos cobrem a maioria dos incidentes de deploy. Marque `verificar` como status check obrigatório em `main` — assim build quebrado não vira produção quebrada.

## Migrations no deploy

Migration não roda "junto" com o deploy do front por acidente. Ordem segura:

1. Aplicar migration **aditiva** (nova coluna/tabela) em produção.
2. Deploy do código que usa a novidade.
3. Só numa release seguinte, remover o que ficou obsoleto.

Assim, em qualquer momento, código antigo e schema novo convivem — que é exatamente o estado durante um rollback.

```bash
supabase db push --linked        # após testar em dev
```

## Domínio

- DNS: `A`/`CNAME` conforme o host; propagação pode levar horas — não deixe para a véspera do lançamento.
- HTTPS automático e redirect de `www` → apex (ou o inverso, mas escolha um e seja consistente).
- Headers básicos:

```json
// vercel.json
{
  "headers": [{
    "source": "/(.*)",
    "headers": [
      { "key": "X-Content-Type-Options", "value": "nosniff" },
      { "key": "X-Frame-Options", "value": "SAMEORIGIN" },
      { "key": "Referrer-Policy", "value": "strict-origin-when-cross-origin" },
      { "key": "Strict-Transport-Security", "value": "max-age=63072000; includeSubDomains" }
    ]
  }]
}
```

- SPA precisa de rewrite para `index.html`, senão refresh em rota interna dá 404.
- Staging com `X-Robots-Tag: noindex` — staging indexado no Google canibaliza a landing real.

## Escolha de host

| Necessidade | Opção |
|---|---|
| Front estático/SPA/SSR, preview por PR | Vercel, Netlify, Cloudflare Pages |
| Função curta perto do banco | Supabase Edge Functions |
| Processo longo, worker, fila | Fly.io, Railway, VPS |
| Latência baixa no Brasil | região `gru` (São Paulo) quando disponível |

Servidor em região errada custa 150–300 ms por requisição — para app com muitas chamadas encadeadas, é a diferença entre rápido e travado.

## Checklist do portão

- [ ] Projetos de banco separados para dev e prod
- [ ] Deploy sai do Git, não da máquina local
- [ ] Variáveis configuradas por ambiente no host
- [ ] `.env.example` atualizado
- [ ] CI com typecheck, lint e build obrigatórios no PR
- [ ] Migration aplicada de forma aditiva, antes do código
- [ ] HTTPS, redirect de www, headers de segurança
- [ ] Staging com `noindex`
- [ ] Rollback de deploy testado
