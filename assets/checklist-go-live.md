# Checklist de go-live

Marque antes de apontar o domínio de produção. Itens fora do tier do projeto podem ser riscados — mas riscados conscientemente, não esquecidos.

## Bloqueia o lançamento

- [ ] Nenhuma chave de servidor no bundle (`bash scripts/audit.sh` limpo nos críticos)
- [ ] RLS habilitada em toda tabela com dado de usuário
- [ ] Testado com dois usuários: um não enxerga o dado do outro
- [ ] Endpoints privados rejeitam requisição sem token (`curl` sem `Authorization` → 401)
- [ ] Rate limit ativo em auth, formulário e endpoints que custam dinheiro
- [ ] Banco de produção separado do de desenvolvimento
- [ ] Variáveis de ambiente configuradas no host, ambiente por ambiente
- [ ] `main` protegida, build passando, tag de release criada
- [ ] Rollback testado ao menos uma vez (promover deploy anterior)
- [ ] Backup do banco ativo e restaurado uma vez para conferir

## Funcional

- [ ] Formulário grava e o lead chega ao destino (e-mail/CRM/webhook)
- [ ] E-mail transacional sai e não cai em spam (SPF, DKIM, DMARC configurados)
- [ ] Fluxos de auth: cadastro, login, logout, reset de senha, sessão expirada
- [ ] Erro de rede e de API externa mostram mensagem tratada, não tela branca
- [ ] Estados vazios, de carregamento e de erro existem em toda tela
- [ ] Testado em mobile real, não só no redimensionamento do DevTools

## Web

- [ ] HTTPS ativo, redirect de www consistente
- [ ] Rotas internas funcionam ao dar refresh (rewrite de SPA)
- [ ] 404 tratada
- [ ] Meta title, description e OG image por página
- [ ] Favicon e manifest
- [ ] `sitemap.xml` e `robots.txt`
- [ ] Staging com `noindex`
- [ ] Lighthouse: performance e acessibilidade ≥ 90 nas páginas principais
- [ ] Imagens em WebP/AVIF, com `width`/`height` e lazy abaixo da dobra

## Medição

- [ ] Error tracking recebendo eventos (dispare um erro de propósito para confirmar)
- [ ] Uptime check configurado com alerta que chega em você
- [ ] Analytics instalado e evento de conversão disparando
- [ ] Pixel/tag de mídia paga validado no modo de teste
- [ ] Alerta de custo de API com teto diário

## Conformidade

- [ ] Política de privacidade linkada
- [ ] Consentimento de contato registrado com data, hora e origem
- [ ] Caminho de exclusão de dado a pedido do titular
- [ ] Nenhum dado pessoal em log ou error tracking

## Depois de subir

- [ ] Abrir o site em aba anônima e percorrer o fluxo principal inteiro
- [ ] Enviar um lead real e confirmar que chegou
- [ ] Conferir o error tracking 24h depois
- [ ] Anotar em `docs/escala.md` o volume inicial e a data
