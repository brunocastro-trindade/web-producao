# Portão 3 — Autenticação e permissão

## Autenticação ≠ autorização

Autenticação responde "quem é você". Autorização responde "você pode fazer isso". Front resolve a primeira parcialmente; a segunda é sempre do server.

## Matriz de permissão — escreva antes de codar

Uma tabela de duas entradas evita metade dos bugs de permissão:

| Recurso | viewer | member | admin | owner |
|---|---|---|---|---|
| Projeto | ler | ler, criar, editar próprio | tudo do tenant | tudo |
| Membros | — | ler | convidar, remover | + transferir posse |
| Faturamento | — | — | ler | alterar plano |
| Chaves de API | — | — | ler | criar, revogar |

Cada célula vira uma policy no banco e um guard no endpoint. Se não sabe preencher a célula, não implemente ainda — descubra a regra primeiro.

## Onde o papel mora

O papel vive no banco (`memberships.role`) ou em custom claim assinado no JWT. Nunca em `localStorage`, nunca em campo que o próprio usuário atualiza.

```ts
// ❌ o usuário edita isso em 5 segundos
if (localStorage.getItem("role") === "admin") { ... }

// ✅ derivado do token, verificado no server
const { data: { user } } = await supabase.auth.getUser(jwt); // valida assinatura
const role = await buscarRole(user.id, tenantId);
if (!["owner", "admin"].includes(role)) return resposta403();
```

`getSession()` lê o storage local e serve para UI. `getUser()` valida o token contra o servidor — use esse no backend.

## Guard de endpoint (padrão reusável)

```ts
// supabase/functions/_shared/auth.ts
export async function exigirUsuario(req: Request) {
  const header = req.headers.get("Authorization");
  if (!header?.startsWith("Bearer ")) throw new HttpError(401, "nao_autenticado");

  const { data, error } = await supabaseAdmin.auth.getUser(header.slice(7));
  if (error || !data.user) throw new HttpError(401, "token_invalido");
  return data.user;
}

export async function exigirPapel(user: User, tenantId: string, papeis: string[]) {
  const { data } = await supabaseAdmin
    .from("memberships").select("role")
    .eq("user_id", user.id).eq("tenant_id", tenantId).single();

  if (!data || !papeis.includes(data.role)) throw new HttpError(403, "sem_permissao");
  return data.role;
}
```

Todo endpoint que não é público começa por `exigirUsuario`. Endpoint que mexe em recurso de tenant começa por `exigirPapel`. Sem exceção "porque é interno" — endpoint interno exposto na internet é endpoint público.

## Proteção de rota no front (UX, não segurança)

```tsx
function RotaProtegida({ children, papeis }: Props) {
  const { user, role, carregando } = useAuth();
  if (carregando) return <Spinner />;
  if (!user) return <Navigate to="/login" replace state={{ de: location.pathname }} />;
  if (papeis && !papeis.includes(role)) return <SemPermissao />;
  return children;
}
```

Isso evita tela quebrada e piscada de conteúdo. Não substitui o guard do server.

## Fluxos de borda que quebram em produção

- **Sessão expirada durante uso**: interceptar 401, tentar refresh uma vez, depois redirecionar preservando a rota de destino.
- **E-mail não confirmado**: definir se bloqueia login ou só limita ações. Decidir, não deixar implícito.
- **Usuário removido do tenant com sessão ativa**: o JWT continua válido até expirar; a checagem de `membership` no server é o que barra.
- **Convite para e-mail já cadastrado**: vincular ao usuário existente, não criar duplicata.
- **Reset de senha**: token de uso único, expiração curta, invalidar sessões ativas após troca.
- **Rota `/admin` sem checagem no server**: o caso clássico — o menu some, a URL funciona.

## Rate limit em auth

Login, signup e reset de senha precisam de limite por IP e por e-mail (5–10 tentativas / 15 min). Sem isso, força bruta e enumeração de contas são triviais. Ver `seguranca-e-rate-limit.md`.

## Checklist do portão

- [ ] Matriz de permissão escrita e refletida em policies
- [ ] Papel derivado do banco/claim, nunca do client
- [ ] Todo endpoint privado com guard de auth + papel
- [ ] `getUser()` (não `getSession()`) na validação server-side
- [ ] Rotas protegidas no front, com estado de carregamento
- [ ] Fluxos de borda tratados
- [ ] Rate limit nos endpoints de autenticação
- [ ] Um usuário de teste por papel, testado de fato
