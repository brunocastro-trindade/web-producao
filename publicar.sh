#!/usr/bin/env bash
# Cria o repositório no GitHub e sobe tudo — histórico, branches e tag.
#
#   bash publicar.sh                      # repo público chamado web-producao
#   bash publicar.sh outro-nome --private
#
# Requer: gh CLI autenticado (`gh auth login`).
# Sem gh? Veja a seção "Sem o gh CLI" no fim deste arquivo.

set -euo pipefail

NOME="${1:-web-producao}"
VISIBILIDADE="${2:---public}"

cd "$(dirname "$0")"

command -v gh >/dev/null || { echo "❌ gh CLI não instalado. Veja o rodapé deste script."; exit 1; }
gh auth status >/dev/null 2>&1 || { echo "❌ Não autenticado. Rode: gh auth login"; exit 1; }

USUARIO=$(gh api user --jq .login)
echo "▶ Criando $USUARIO/$NOME ($VISIBILIDADE)"

gh repo create "$NOME" "$VISIBILIDADE" \
  --source=. --remote=origin \
  --description "Skill de engenharia para landing pages, sites e web apps prontos para produção — RLS, auth, rate limit, deploy e observabilidade"

git push -u origin main
git push origin develop
git push origin --tags

echo "▶ Protegendo main"
gh api -X PUT "repos/$USUARIO/$NOME/branches/main/protection" \
  -H "Accept: application/vnd.github+json" \
  -f "required_status_checks[strict]=true" \
  -f "required_status_checks[contexts][]=validar" \
  -f "enforce_admins=false" \
  -f "required_pull_request_reviews[required_approving_review_count]=0" \
  -f "restrictions=" \
  -f "allow_force_pushes=false" \
  -f "allow_deletions=false" >/dev/null 2>&1 \
  && echo "  ✅ main protegida" \
  || echo "  ⚠️  proteção de branch indisponível (repo privado em plano free) — configure manualmente se tornar público"

echo "▶ Publicando release v1.0.0"
zip -qr /tmp/web-producao.skill . -x '.git/*' '.github/*' 'publicar.sh' 'README.md' 'LICENSE'
gh release create v1.0.0 /tmp/web-producao.skill \
  --title "v1.0.0" \
  --notes "Primeira versão: classificação por tier, 10 portões de produção, auditor pré-deploy e checklist de go-live.

Baixe o \`web-producao.skill\` e clique em **Save skill** no Claude para instalar."

echo
echo "✅ Pronto: https://github.com/$USUARIO/$NOME"

# ─────────────────────────────────────────────────────────────
# Sem o gh CLI
#
# 1. Crie o repo vazio em https://github.com/new (sem README, sem .gitignore)
# 2. Rode aqui dentro:
#
#      git remote add origin git@github.com:SEU-USUARIO/web-producao.git
#      git push -u origin main
#      git push origin develop
#      git push origin --tags
#
# 3. Settings → Branches → Add rule em `main`:
#    require PR, require status check `validar`, bloquear force push
# ─────────────────────────────────────────────────────────────
