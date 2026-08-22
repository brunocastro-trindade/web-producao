# Portão 8 — Cache

## Princípio

Cache troca frescor por velocidade e custo. As duas perguntas obrigatórias antes de cachear qualquer coisa: **por quanto tempo esse dado pode estar velho?** e **quem invalida quando muda?** Cache sem resposta para a segunda vira bug de dado fantasma — o pior tipo, porque só aparece para alguns usuários.

## As camadas, da mais barata para a mais cara

```
1. Build       → conteúdo que não muda entre deploys (landing estática)
2. CDN/Edge    → assets com hash, resposta pública
3. Servidor    → resultado de query pesada ou API externa (KV/Redis/tabela)
4. Banco       → materialized view, coluna denormalizada
5. Client      → React Query/SWR, sessionStorage
```

Resolver na camada mais externa possível é sempre mais barato. Landing de campanha inteira cabe na camada 1 — não invente Redis para ela.

## 1–2. Estático e CDN

Bundler com hash no nome (`app-a3f9b1.js`) permite cache eterno com segurança: mudou o conteúdo, mudou o nome.

```
/assets/*    Cache-Control: public, max-age=31536000, immutable
/index.html  Cache-Control: no-cache
```

`index.html` sem cache é o que faz o usuário receber a versão nova; ele aponta para os assets novos, que já estão no CDN.

Imagens: WebP/AVIF, `width`/`height` no HTML (evita layout shift), `loading="lazy"` abaixo da dobra, `preload` só no LCP.

## 3. Servidor — o que corta custo de verdade

Cache por hash do input em resultado caro (IA, relatório, scraping):

```ts
const hash = await sha256(JSON.stringify({ url, tipo, versaoPrompt: "v3" }));

const { data: cached } = await db.from("cache_analises")
  .select("resultado").eq("hash", hash)
  .gt("expira_em", new Date().toISOString()).maybeSingle();

if (cached) return json(cached.resultado);   // custo zero

const resultado = await chamarIA(url, tipo);
await db.from("cache_analises").upsert({
  hash, resultado, expira_em: new Date(Date.now() + 24 * 3600_000)
});
return json(resultado);
```

Incluir a versão do prompt no hash é o detalhe que evita servir resultado de um prompt antigo depois de melhorá-lo.

TTLs típicos: cotação de cripto 30–60 s · catálogo/planos 5–15 min · análise de IA 6–24 h · resultado determinístico (mesmo input → mesmo output) sem expiração, invalidado por versão.

## 4. Banco

- `materialized view` para dashboard com agregação pesada, com `refresh` agendado.
- Contador denormalizado (`total_leads` na tabela do projeto) atualizado por trigger, em vez de `count(*)` a cada tela.
- Antes de cachear query lenta, rode `explain analyze` — muitas vezes o problema é índice faltando, e aí cache só esconde o defeito.

## 5. Client

```ts
useQuery({
  queryKey: ["leads", tenantId, filtro],
  queryFn: buscarLeads,
  staleTime: 60_000,      // 1 min sem refetch
  gcTime: 5 * 60_000
});

// invalidação explícita na escrita
await criarLead(dados);
queryClient.invalidateQueries({ queryKey: ["leads", tenantId] });
```

`staleTime: 0` (default) refaz a query a cada foco de janela — em app com muita navegação isso multiplica requisições sem necessidade. Dado que muda por ação do próprio usuário: `staleTime` alto + invalidação na mutação.

## Invalidação — os três padrões

- **TTL**: expira sozinho. Simples, aceita janela de dado velho.
- **Na escrita**: quem grava limpa a chave. Preciso, exige disciplina em todo caminho de escrita.
- **Por versão**: a chave inclui uma versão (`v3:hash`); subir a versão descarta tudo. Ideal para mudança de lógica/prompt.

Combine: TTL como rede de segurança + invalidação na escrita para precisão.

## Não cacheie

Resposta que depende de permissão sem incluir o usuário na chave — é assim que um usuário vê o dashboard de outro. Se a resposta varia por usuário, a chave varia por usuário, ou o cache é privado (`Cache-Control: private`).

## Checklist do portão

- [ ] Assets com hash e cache longo; `index.html` sem cache
- [ ] Resultado de IA/query pesada cacheado por hash do input
- [ ] TTL definido e justificado por tipo de dado
- [ ] Invalidação explícita nos caminhos de escrita
- [ ] `staleTime` pensado no client
- [ ] Nenhuma resposta dependente de permissão em cache compartilhado
- [ ] Índice verificado antes de cachear query lenta
