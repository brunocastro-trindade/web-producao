# Portão 5 — Integrações com APIs externas

## Premissa

Todo serviço externo vai falhar, ficar lento ou mudar contrato. A integração não é "chamar o endpoint" — é decidir o que acontece quando ele não responde.

## Anatomia de uma chamada correta

```ts
async function chamarExterno<T>(url: string, init: RequestInit, tentativas = 3): Promise<T> {
  for (let i = 0; i < tentativas; i++) {
    const ctrl = new AbortController();
    const timer = setTimeout(() => ctrl.abort(), 10_000);   // 1. timeout sempre

    try {
      const res = await fetch(url, { ...init, signal: ctrl.signal });

      if (res.status === 429 || res.status >= 500) {        // 2. retry só em transitório
        const espera = Number(res.headers.get("retry-after")) * 1000
          || 2 ** i * 500 + Math.random() * 300;            // backoff + jitter
        await new Promise(r => setTimeout(r, espera));
        continue;
      }
      if (!res.ok) throw new HttpError(res.status, await res.text()); // 4xx: não insiste
      return await res.json() as T;

    } catch (e) {
      if (i === tentativas - 1) throw e;
    } finally {
      clearTimeout(timer);
    }
  }
  throw new Error("falha_apos_retries");
}
```

Retry em 4xx só multiplica erro: input inválido continua inválido. Jitter no backoff evita que todos os seus clientes voltem no mesmo milissegundo.

## Idempotência

Toda ação que cobra, cria ou dispara precisa ser segura para repetir — porque timeout não diz se o outro lado processou.

```ts
// chave estável derivada da intenção, não do momento
const chave = `checkout:${userId}:${planoId}:${new Date().toISOString().slice(0,10)}`;

await stripe.checkout.sessions.create(params, { idempotencyKey: chave });
```

Sem suporte nativo do provedor: grave a intenção no seu banco com `unique` antes de chamar, e consulte esse registro antes de repetir.

## Webhooks recebidos

```ts
Deno.serve(async (req) => {
  const assinatura = req.headers.get("stripe-signature");
  const corpo = await req.text();               // corpo cru — não parseie antes

  let evento;
  try {
    evento = stripe.webhooks.constructEvent(corpo, assinatura!, SEGREDO);
  } catch { return new Response("assinatura invalida", { status: 400 }); }

  // dedupe: o provedor reenvia o mesmo evento
  const { error } = await db.from("webhook_eventos")
    .insert({ id: evento.id, tipo: evento.type, payload: evento });
  if (error?.code === "23505") return new Response("ok", { status: 200 }); // duplicata

  // responde rápido; processamento pesado vai para fila/job
  processarAsync(evento.id);
  return new Response("ok", { status: 200 });
});
```

Três regras: valide a assinatura, responda em menos de alguns segundos, e trate reentrega como normal.

## Guardar o resultado

Não dependa de re-consultar o terceiro para montar uma tela. Persistir localmente resolve latência, custo, quota e o dia em que o serviço cai.

Grave também os metadados que você vai querer numa investigação: id da requisição do provedor, timestamp, modelo/versão usada, custo estimado, status.

## Chamadas de IA especificamente

- Um endpoint seu na frente, com auth e rate limit (nunca a chave no client).
- Timeout mais generoso (30–120s) e streaming quando a espera é visível ao usuário.
- Cache por hash do input — prompts repetidos são a maior fonte de custo evitável (ver `cache.md`).
- Teto de custo por usuário/dia gravado no banco e verificado antes de chamar.
- Log de tokens de entrada/saída por chamada para saber onde o dinheiro vai.

## Segredos e escopo

- Credencial só no server, uma por ambiente (dev e prod nunca compartilham chave).
- Escopo mínimo: token de leitura para o que só lê.
- Rotação documentada: onde a chave está, quem gera, o que quebra ao trocar.

## Checklist do portão

- [ ] Timeout explícito em toda chamada externa
- [ ] Retry com backoff só em 429/5xx/rede
- [ ] Idempotência em ação que cobra ou cria
- [ ] Webhook com assinatura validada e dedupe
- [ ] Resultado relevante persistido localmente
- [ ] Erro do terceiro vira mensagem tratada, não tela branca
- [ ] Chaves server-only, separadas por ambiente
- [ ] Custo por chamada registrado quando o serviço é pago
