#!/usr/bin/env bash
# Auditoria pré-deploy — varre o repositório pelos achados mais comuns
# dos 10 portões. Uso: bash audit.sh [caminho-do-projeto]
#
# Não substitui revisão humana: é uma varredura de superfície que pega
# o que costuma passar despercebido. Falso positivo é esperado — leia
# cada achado antes de agir.

set -uo pipefail
RAIZ="${1:-.}"
cd "$RAIZ" || { echo "Caminho inválido: $RAIZ"; exit 1; }

VERMELHO='\033[0;31m'; AMARELO='\033[0;33m'; VERDE='\033[0;32m'; NC='\033[0m'
CRITICOS=0; AVISOS=0

critico() { echo -e "${VERMELHO}🔴 CRÍTICO${NC} [$1] $2"; CRITICOS=$((CRITICOS+1)); }
aviso()   { echo -e "${AMARELO}🟡 AVISO${NC}   [$1] $2"; AVISOS=$((AVISOS+1)); }
ok()      { echo -e "${VERDE}🟢 OK${NC}      [$1] $2"; }

# diretórios de código do client
DIRS_CLIENT=$(ls -d src app components pages 2>/dev/null || true)
EXCL="--exclude-dir=node_modules --exclude-dir=.git --exclude-dir=dist --exclude-dir=build --exclude-dir=.next --exclude-dir=.vercel"

echo "════════════════════════════════════════════════"
echo " Auditoria web-producao — $(basename "$(pwd)")"
echo "════════════════════════════════════════════════"
echo

echo "── Portão 1 · Camadas e secrets ──"

if [ -n "$DIRS_CLIENT" ]; then
  # shellcheck disable=SC2086
  ACHADO=$(grep -rEln "(service_role|sk_live_|sk_test_|sk-ant-|SUPABASE_SERVICE_ROLE)" $DIRS_CLIENT $EXCL 2>/dev/null || true)
  [ -n "$ACHADO" ] && critico "P1" "Secret de servidor no código do client:
$(echo "$ACHADO" | sed 's/^/          /')" \
    || ok "P1" "Nenhuma secret de servidor no código do client"
else
  aviso "P1" "Não encontrei diretório de código do client (src/, app/, components/)"
fi

# shellcheck disable=SC2086
EXPOSTA=$(grep -rEho "(VITE_|NEXT_PUBLIC_|PUBLIC_)[A-Z0-9_]*(SECRET|SERVICE_ROLE|PRIVATE|PASSWORD|_TOKEN|API_KEY)" . $EXCL 2>/dev/null | sort -u || true)
[ -n "$EXPOSTA" ] && critico "P1" "Variável com cara de secret exposta por prefixo público:
$(echo "$EXPOSTA" | sed 's/^/          /')" \
  || ok "P1" "Nenhuma variável sensível com prefixo público"

ENVS=$(git ls-files 2>/dev/null | grep -E "^\.env" | grep -v "\.example$" || true)
[ -n "$ENVS" ] && critico "P1" "Arquivo .env versionado: $ENVS (rotacione as chaves)" \
  || ok "P1" ".env não versionado"

[ -f ".env.example" ] && ok "P1" ".env.example presente" || aviso "P1" "Sem .env.example — quem clonar não sabe o que configurar"

echo
echo "── Portão 2 · Dados e RLS ──"

MIGR=$(ls supabase/migrations/*.sql migrations/*.sql db/migrations/*.sql 2>/dev/null || true)
if [ -n "$MIGR" ]; then
  SEM_RLS=""
  for arq in $MIGR; do
    TABELAS=$(grep -Eio "create table (if not exists )?(public\.)?[a-z0-9_]+" "$arq" | awk '{print $NF}' | sed 's/public\.//' || true)
    for t in $TABELAS; do
      grep -qiE "alter table (public\.)?$t enable row level security" $MIGR || SEM_RLS="$SEM_RLS $t"
    done
  done
  [ -n "$SEM_RLS" ] && critico "P2" "Tabela criada sem 'enable row level security':$SEM_RLS" \
    || ok "P2" "Todas as tabelas das migrations habilitam RLS"
else
  aviso "P2" "Nenhuma migration encontrada — schema alterado pelo painel não é versionado nem revisável"
fi

echo
echo "── Portão 4 · Git e branches ──"

if [ -d ".git" ]; then
  ok "P4" "Repositório Git inicializado"
  BRANCHES=$(git branch -a --format='%(refname:short)' 2>/dev/null || true)
  echo "$BRANCHES" | grep -qE "(^|/)develop$" && ok "P4" "Branch develop existe" \
    || aviso "P4" "Sem branch develop — não há ambiente de integração separado de produção"
  git tag | head -1 | grep -q . && ok "P4" "Existem tags de release" \
    || aviso "P4" "Nenhuma tag — sem alvo claro de rollback"
  [ -f ".gitignore" ] && grep -q "\.env" .gitignore && ok "P4" ".gitignore cobre .env" \
    || critico "P4" ".gitignore ausente ou sem .env"
else
  critico "P4" "Sem repositório Git — nenhum histórico, nenhum rollback"
fi

echo
echo "── Portão 6 · Deploy e ambientes ──"

CI=$(ls .github/workflows/*.yml .github/workflows/*.yaml .gitlab-ci.yml 2>/dev/null || true)
[ -n "$CI" ] && ok "P6" "Pipeline de CI presente" || aviso "P6" "Sem CI — build quebrado só aparece em produção"

if [ -f "package.json" ]; then
  grep -q "\"build\"" package.json && ok "P6" "Script de build definido" || aviso "P6" "Sem script de build"
  grep -qE "\"(typecheck|tsc)\"" package.json || aviso "P6" "Sem script de typecheck"
fi

echo
echo "── Portão 7 · Segurança ──"

# shellcheck disable=SC2086
CORS=$(grep -rEln "Access-Control-Allow-Origin[\"' ]*[:,][\"' ]*\*" . $EXCL 2>/dev/null || true)
[ -n "$CORS" ] && aviso "P7" "CORS com '*' encontrado:
$(echo "$CORS" | sed 's/^/          /')" || ok "P7" "Nenhum CORS aberto com '*'"

# shellcheck disable=SC2086
RL=$(grep -rEln "(rate.?limit|ratelimit|consumir_limite|Retry-After|429)" . $EXCL 2>/dev/null | head -5 || true)
[ -n "$RL" ] && ok "P7" "Há sinais de rate limiting no código" \
  || critico "P7" "Nenhum sinal de rate limiting — endpoints abertos a abuso e custo"

# shellcheck disable=SC2086
VALID=$(grep -rEln "(from ['\"]zod|zod\)|safeParse|pydantic|BaseModel)" . $EXCL 2>/dev/null | head -3 || true)
[ -n "$VALID" ] && ok "P7" "Há validação com schema" || aviso "P7" "Nenhuma validação por schema detectada (zod/pydantic)"

echo
echo "── Portão 10 · Observabilidade ──"

# shellcheck disable=SC2086
OBS=$(grep -rEln "(@sentry|Sentry\.init|bugsnag|rollbar|posthog|logtail)" . $EXCL 2>/dev/null | head -3 || true)
[ -n "$OBS" ] && ok "P10" "Error tracking configurado" \
  || critico "P10" "Sem error tracking — você não fica sabendo quando quebra"

echo
echo "════════════════════════════════════════════════"
echo -e " ${VERMELHO}$CRITICOS críticos${NC} · ${AMARELO}$AVISOS avisos${NC}"
echo "════════════════════════════════════════════════"
echo
[ "$CRITICOS" -gt 0 ] && echo "Resolva os críticos antes do deploy de produção." && exit 1
echo "Nenhum bloqueador encontrado na varredura automática."
exit 0
