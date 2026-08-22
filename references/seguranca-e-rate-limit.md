# Portão 7 — Segurança e rate limiting

## O risco concreto

Endpoint aberto que chama IA, envia e-mail ou grava no banco é um custo variável exposto na internet. Um script simples chamando seu `/api/gerar` em loop durante a madrugada produz fatura de quatro dígitos e serviço indisponível. Rate limit não é refinamento — é o fusível.

## Onde limitar e quanto

| Endpoint | Limite sugerido | Motivo |
|---|---|---|
| Login / signup / reset | 5–10 / 15 min por IP **e** por e-mail | força bruta, enumeração |
| Formulário público | 3–5 / min por IP | spam, lead sujo |
| Leitura autenticada | 60–120 / min por usuário | proteção geral |
| Escrita autenticada | 20–30 / min por usuário | abuso, loop de bug no client |
| IA / e-mail / SMS / scraping | 5–10 / min + teto diário por usuário | custo direto |

Números são ponto de partida. Ajuste com dado real, começando restritivo — afrouxar depois é trivial, apertar depois de um incidente é tarde.

## Implementação simples (Edge Function + Postgres)

```sql
create table public.rate_limits (
  chave       text primary key,
  contador    int not null default 0,
  janela_fim  timestamptz not null
);

create or replace function public.consumir_limite(
  p_chave text, p_max int, p_janela_seg int
) returns boolean language plpgsql as $$
declare v_contador int;
begin
  insert into public.rate_limits (chave, contador, janela_fim)
    values (p_chave, 1, now() + make_interval(secs => p_janela_seg))
  on conflict (chave) do update
    set contador = case when public.rate_limits.janela_fim < now() then 1
                        else public.rate_limits.contador + 1 end,
        janela_fim = case when public.rate_limits.janela_fim < now()
                          then now() + make_interval(secs => p_janela_seg)
                          else public.rate_limits.janela_fim end
  returning contador into v_contador;

  return v_contador <= p_max;
end $$;
```

```ts
const ip = req.headers.get("x-forwarded-for")?.split(",")[0] ?? "desconhecido";
const chave = `gerar:${user?.id ?? ip}`;
const { data: permitido } = await db.rpc("consumir_limite",
  { p_chave: chave, p_max: 10, p_janela_seg: 60 });

if (!permitido) {
  return new Response(JSON.stringify({ erro: "limite_excedido" }), {
    status: 429, headers: { "Retry-After": "60", "Content-Type": "application/json" }
  });
}
```

Volume alto pede Upstash Redis ou o rate limit do próprio edge (Cloudflare/Vercel) — Postgres a cada request vira gargalo. Para T1/T2 essa versão resolve.

Sempre limite por usuário **e** por IP: só por IP pune escritório inteiro atrás de NAT; só por usuário deixa o abuso anônimo passar.

## Validação de input no server

```ts
import { z } from "zod";

const Entrada = z.object({
  url: z.string().url().max(2000),
  profundidade: z.number().int().min(1).max(5).default(1),
  email: z.string().email().max(254)
});

const parsed = Entrada.safeParse(await req.json());
if (!parsed.success) {
  return json({ erro: "entrada_invalida", detalhes: parsed.error.flatten() }, 400);
}
```

Validar no client é UX. O server valida de novo, sempre, porque `curl` ignora seu formulário. Limites de tamanho (`max`) importam: campo de texto sem teto vira vetor de custo quando alimenta IA.

## CORS

```ts
const permitidos = ["https://dominio.com", "https://staging.dominio.com"];
const origem = req.headers.get("origin") ?? "";
const cors = {
  "Access-Control-Allow-Origin": permitidos.includes(origem) ? origem : permitidos[0],
  "Access-Control-Allow-Headers": "authorization, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS"
};
```

`*` com credenciais é bloqueado pelo browser e, onde funciona, entrega sua API a qualquer site.

## Erros que não vazam

```ts
catch (e) {
  const id = crypto.randomUUID();
  console.error(JSON.stringify({ id, erro: String(e), stack: e.stack })); // vai pro log
  return json({ erro: "erro_interno", id }, 500);                          // vai pro usuário
}
```

Stack trace, nome de tabela e query no response entregam o mapa do sistema. O id de correlação permite achar o caso no log sem expor nada.

## Formulário público

- Honeypot: campo escondido por CSS; preenchido = bot, descarta em silêncio.
- Tempo mínimo de preenchimento (< 2s é robô).
- Turnstile/hCaptcha quando o volume de spam justificar.
- Sanitizar antes de exibir dado enviado por usuário em qualquer painel (XSS armazenado).

## LGPD — o mínimo

- Coletar só o necessário e dizer para quê no próprio formulário.
- Consentimento explícito para contato de marketing, com registro de data/hora e origem.
- Política de privacidade linkada na landing.
- Caminho de exclusão de dado a pedido do titular.
- Dado pessoal fora de log e fora de error tracking.

## Checklist do portão

- [ ] Rate limit em auth, formulários e endpoints caros
- [ ] Limite por IP e por usuário
- [ ] Teto diário de custo em endpoints de IA
- [ ] Validação com schema no server, com limites de tamanho
- [ ] CORS restrito a domínios reais
- [ ] Erros genéricos com id de correlação
- [ ] Honeypot/captcha em formulário público
- [ ] Nenhum dado pessoal em log
- [ ] Dependências sem vulnerabilidade crítica (`npm audit`)
