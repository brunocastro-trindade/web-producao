# Portão 10 — Observabilidade

## Princípio

Sem observabilidade, quem descobre o bug é o cliente — e ele descobre por WhatsApp, dois dias depois, já irritado. O objetivo é simples: **o erro chega até você antes da reclamação, com contexto suficiente para reproduzir**.

Três perguntas que o sistema precisa responder a qualquer hora: está no ar? está quebrando? quanto está custando?

## 1. Error tracking

Sentry (plano free cobre projeto pequeno) ou equivalente, no front **e** no back.

```ts
// src/main.tsx
import * as Sentry from "@sentry/react";

Sentry.init({
  dsn: import.meta.env.VITE_SENTRY_DSN,
  environment: import.meta.env.MODE,            // separa prod de preview
  release: import.meta.env.VITE_COMMIT_SHA,     // liga o erro ao commit
  tracesSampleRate: 0.1,
  beforeSend(evento) {
    delete evento.user?.email;                  // sem dado pessoal
    return evento;
  }
});
```

`environment` e `release` são o que transformam "deu erro" em "deu erro na v0.4.1, só em produção, desde ontem".

No back, capture com contexto útil e nenhum dado sensível:

```ts
Sentry.captureException(erro, {
  tags: { endpoint: "analisar", tenant: tenantId },
  extra: { requestId, duracaoMs }
});
```

Erro esperado (validação, 404) não vai para o tracker — ruído constante faz você parar de olhar. Só o que é defeito.

## 2. Error boundary no front

```tsx
<Sentry.ErrorBoundary fallback={<TelaDeErro />} showDialog={false}>
  <App />
</Sentry.ErrorBoundary>
```

Sem boundary, um erro de render deixa a tela branca — e branco não gera suporte, gera abandono.

## 3. Log estruturado

```ts
console.log(JSON.stringify({
  nivel: "info", evento: "analise_concluida",
  requestId, userId, duracaoMs: 3412, tokens: 1820, custoUsd: 0.021
}));
```

JSON em vez de texto solto permite filtrar e somar depois. O `requestId` (gerado na entrada, devolvido no erro ao usuário) é o que liga a reclamação ao log.

Nunca logue: token, senha, chave, CPF, e-mail completo, corpo de requisição com dado pessoal.

## 4. Uptime

Check externo (UptimeRobot, Better Stack, Cronitor) a cada 5 min no domínio de produção, com alerta por e-mail/Telegram. Monitore também um endpoint de health que toque o banco — o front pode estar no ar com o banco fora.

```ts
// GET /api/health
const { error } = await db.from("health").select("1").limit(1);
return json({ ok: !error, versao: RELEASE }, error ? 503 : 200);
```

## 5. Métricas de negócio

Erro zero com conversão zero também é falha. O mínimo:

- Conversão do formulário (visitas → leads) — se cair a pique, algo quebrou antes do erro aparecer.
- Custo diário de API paga, por serviço.
- Taxa de erro por endpoint.
- p95 de latência nos caminhos principais.

Analytics de front: Plausible/Umami (leves, sem cookie banner) ou GA4 quando a exigência for de mídia paga. Marque os eventos que representam dinheiro: envio de formulário, clique no WhatsApp, início de checkout.

## 6. Alertas com destino real

Alerta que ninguém lê não existe. Configure poucos e certeiros:

| Condição | Canal |
|---|---|
| Site fora do ar | Telegram/SMS — imediato |
| Taxa de erro > 5% em 10 min | Telegram |
| Custo de API > teto diário | e-mail + bloqueio automático |
| Erro novo (primeira ocorrência) | e-mail |

Custo com bloqueio automático é o único alerta que também age sozinho — porque às 3h da manhã ninguém vai reagir a tempo.

## Checklist do portão

- [ ] Error tracking no front e no back, com `environment` e `release`
- [ ] Error boundary com tela de fallback
- [ ] Log estruturado com id de correlação
- [ ] Nenhum dado pessoal em log ou tracker
- [ ] Uptime check com alerta
- [ ] Endpoint de health que toca o banco
- [ ] Métricas de conversão e custo acompanhadas
- [ ] Alertas com destino que alguém realmente lê
