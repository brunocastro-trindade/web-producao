# Portão 1 — Camadas e secrets

## O modelo mental

Três camadas, com uma fronteira de confiança clara:

```
[ Browser ]  público, hostil, inspecionável
     │  chama só a sua API
[ Server ]   Edge Function / route handler / worker  ← fronteira de confiança
     │  guarda secrets, valida, decide regra de negócio
[ Dados ]    Postgres com RLS + serviços externos pagos
```

Tudo que cruza para o browser é público. Minificação não é ofuscação: `Ctrl+U`, aba Network e o bundle no DevTools mostram string por string.

## O que pode e o que não pode ir ao client

| Pode | Não pode |
|---|---|
| URL do projeto Supabase | `service_role` key |
| `anon` key (protegida por RLS) | `sk_live_*`, `sk_test_*` do Stripe |
| ID público de analytics/pixel | Chave da Anthropic/OpenAI |
| Feature flag de UI | Token de e-mail (Resend, SendGrid) |
| Preço exibido | Preço que valida a cobrança |

Regra prática: se vazar essa string, alguém consegue gastar dinheiro meu ou ler dado de outro usuário? Então é server-only.

## Convenção de nomes

```bash
# .env.example — commitado, sem valores
VITE_SUPABASE_URL=
VITE_SUPABASE_ANON_KEY=

# server-only: SEM prefixo VITE_/NEXT_PUBLIC_
SUPABASE_SERVICE_ROLE_KEY=
ANTHROPIC_API_KEY=
STRIPE_SECRET_KEY=
RESEND_API_KEY=
```

Qualquer bundler que exponha por prefixo (`VITE_`, `NEXT_PUBLIC_`, `PUBLIC_`) segue a mesma lógica: prefixo = declaração pública. Trate o prefixo como assinatura de consentimento.

## Padrão de proxy para serviço externo

Errado — chave no browser:

```ts
// ❌ src/lib/ai.ts
const res = await fetch("https://api.anthropic.com/v1/messages", {
  headers: { "x-api-key": import.meta.env.VITE_ANTHROPIC_KEY }
});
```

Certo — front chama backend, backend chama terceiro:

```ts
// ✅ src/lib/ai.ts (client)
const res = await fetch("/api/analisar", {
  method: "POST",
  headers: { "Content-Type": "application/json" },
  body: JSON.stringify({ url })
});
```

```ts
// ✅ supabase/functions/analisar/index.ts (server)
const apiKey = Deno.env.get("ANTHROPIC_API_KEY")!; // nunca chega ao client
// valida input → checa auth → aplica rate limit → chama a API → grava → responde
```

## Regra de negócio não mora no front

O client pode esconder o botão "Exportar CSV" para o plano free — isso é UX. Mas quem decide se a exportação acontece é o server, porque o usuário pode chamar o endpoint direto com `curl`.

Coisas que **sempre** são decididas no server: preço e desconto, cota/créditos restantes, papel e permissão, elegibilidade a trial, contagem de uso.

## Verificação rápida

```bash
# secret com cara de server no código do client
grep -rEn "(service_role|sk_live|sk_test|sk-ant|SECRET_KEY)" src/ app/ components/

# secret sendo exposta por prefixo público
grep -rEn "(VITE_|NEXT_PUBLIC_)[A-Z_]*(SECRET|SERVICE_ROLE|PRIVATE|_KEY)" .

# .env versionado
git ls-files | grep -E "^\.env" 
```

Se algo aparecer: rotacione a chave antes de qualquer coisa. Remover do código não invalida a chave que já vazou no histórico do Git.
