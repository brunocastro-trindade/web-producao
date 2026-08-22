# Portão 2 — Dados e RLS

## Princípio

Com a `anon` key no browser, **a RLS é a sua única camada de autorização no banco**. Sem ela, qualquer visitante que abra o DevTools lê a tabela inteira. Por isso a RLS entra na mesma migration que cria a tabela — nunca "depois".

RLS ligada sem policy = ninguém acessa. Esse default fecha, e é o correto: você libera acesso conscientemente, uma policy por vez.

## Padrão de migration

```sql
-- supabase/migrations/20260822_120000_create_leads.sql
create table public.leads (
  id          uuid primary key default gen_random_uuid(),
  nome        text not null,
  email       text not null,
  telefone    text,
  origem      text,
  owner_id    uuid references auth.users(id) on delete cascade,
  created_at  timestamptz not null default now()
);

alter table public.leads enable row level security;

-- formulário público: qualquer um envia, ninguém lê
create policy "leads_insert_publico"
  on public.leads for insert
  to anon, authenticated
  with check (true);

-- dono lê os próprios
create policy "leads_select_proprio"
  on public.leads for select
  to authenticated
  using (auth.uid() = owner_id);

create policy "leads_update_proprio"
  on public.leads for update
  to authenticated
  using (auth.uid() = owner_id)
  with check (auth.uid() = owner_id);

create index leads_owner_id_idx on public.leads (owner_id);
create index leads_created_at_idx on public.leads (created_at desc);
```

`using` filtra o que a linha permite ler/alterar; `with check` valida a linha resultante da escrita. `update` precisa dos dois — senão o usuário move o registro para outro dono.

## Multi-tenant

Isolamento por `tenant_id` só é seguro se o `tenant_id` vier do **servidor**, nunca do body da requisição.

```sql
create table public.memberships (
  user_id   uuid references auth.users(id) on delete cascade,
  tenant_id uuid references public.tenants(id) on delete cascade,
  role      text not null check (role in ('owner','admin','member','viewer')),
  primary key (user_id, tenant_id)
);
alter table public.memberships enable row level security;

-- função estável evita subquery repetida em toda policy
create or replace function public.tenants_do_usuario()
returns setof uuid
language sql stable security definer set search_path = public as $$
  select tenant_id from public.memberships where user_id = auth.uid();
$$;

create policy "projetos_select_do_tenant"
  on public.projetos for select
  to authenticated
  using (tenant_id in (select public.tenants_do_usuario()));

create policy "projetos_delete_admin"
  on public.projetos for delete
  to authenticated
  using (exists (
    select 1 from public.memberships m
    where m.user_id = auth.uid()
      and m.tenant_id = projetos.tenant_id
      and m.role in ('owner','admin')
  ));
```

`security definer` exige `set search_path` fixo — sem isso a função é um vetor de escalonamento de privilégio.

## Armadilhas comuns

- **View sem `security_invoker`**: uma view sobre tabela protegida roda com privilégio do dono e fura a RLS. Use `create view ... with (security_invoker = on)`.
- **Storage sem policy**: buckets do Supabase têm RLS própria em `storage.objects`. Bucket privado sem policy de leitura por dono expõe upload de todo mundo por URL adivinhável.
- **`service_role` no backend sem filtro manual**: essa chave ignora RLS por design. Ao usá-la em Edge Function, filtre por `user_id` explicitamente no código.
- **Coluna sensível na mesma tabela**: RLS é por linha, não por coluna. Dado que nem o dono pode ver (hash, custo interno) vai para outra tabela ou fica atrás de uma view.

## Teste que vale mais que revisão visual

```sql
-- roda como usuário anônimo: deve retornar 0 linhas
set local role anon;
select count(*) from public.leads;
reset role;
```

E no app: crie dois usuários de teste, logue como o segundo e tente ler o registro do primeiro pelo id. Se voltar dado, a policy está errada.

## Checklist do portão

- [ ] Toda tabela nova com `enable row level security` na mesma migration
- [ ] Policy nomeada por operação e intenção
- [ ] Isolamento derivado de `auth.uid()`, nunca de campo do request
- [ ] Índice nas colunas usadas nas policies (elas rodam em todo query)
- [ ] Views com `security_invoker`
- [ ] Buckets de storage com policy
- [ ] Migrations em arquivo, aplicadas em dev antes de prod
