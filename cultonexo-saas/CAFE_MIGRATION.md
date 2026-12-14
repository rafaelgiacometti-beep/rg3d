# Módulo Café e Cantina — integração nativa

Estado: fase 1, revisão e staging. Não publicado em produção.

## Arquitetura

Um único CultoNexo, com licença do módulo por organização, identidade configurável, autenticação central e permissões específicas para atendimento, caixa, cozinha e gestão. O catálogo inicial em `sql/cafe_catalog_staging.sql` depende do schema SaaS dedicado. Não executar sobre o projeto legado.

## Etapas obrigatórias

1. Preparar ambiente de teste dedicado; testar acesso com duas organizações e utilizadores de diferentes níveis. Validar RLS, acesso anónimo negado e impossibilidade de alterar a organização de um registo.
2. Implementar combos, stock e movimentos, pedidos, linhas, pagamentos registados, senhas, despesas, Marmitex, relatórios e integração financeira. Usar chaves compostas por organização para relações; totais, transições e stock validados no servidor. Definir funções e permissões de caixa/cozinha/gestão com privilégio mínimo.
3. Criar menu público e pedidos com identificação de organização validada no servidor, tokens de pedido, limites de requisições e proteção contra duplicação. Nunca disponibilizar tabelas privadas diretamente ao público.
4. Implementar telas nativas no CultoNexo; manter a identidade de cada igreja configurável.
5. Exportar backup completo dos dados, validar restauro em ambiente isolado, migrar com correspondência explícita de organização, preservar históricos e reconciliar quantidades, totais e pagamentos. Migrar contas e permissões sem copiar senhas ou segredos. Testar integrações e QR codes.
6. Só após testes funcionais e RSS 1.0, coordenar corte de escrita no legado, importar alterações finais, validar novamente, publicar módulo nativo e redirecionar links antigos. Manter retorno controlado e evitar gravações simultâneas nos dois sistemas.
7. Arquivar o app antigo e retirar acessos técnicos obsoletos depois de validado o retorno e o período de retenção. Não apagar dados históricos ou infraestrutura partilhada.

## Critérios de aceite fase 1

- Catálogos de duas igrejas nunca se cruzam.
- Organização desativada ou módulo não licenciado não permite acesso.
- Nível view lê apenas a sua organização; apenas manage altera catálogo.
- Não se altera organization_id nem id pelo cliente.
- Anónimo não consegue ler nem escrever tabelas do catálogo.
- Nenhuma alteração em produção nesta fase.


## Entregas desta fase
- Interface nativa de catálogo: leitura, criação e ativação de produtos.
- `cafe_operations_staging.sql`: registo interno de pedidos, stock e idempotência.
- `cafe_combos_staging.sql`: combos configuráveis e consumo agregado de stock, incluindo artigos sem stock controlado.
- `cafe_history_import_staging.sql`: importação única, com arquivo privado, produtos, combos, stock e histórico financeiro sem reabrir pedidos.
- Workflow de CI: executa as migrações em PostgreSQL descartável com autenticação simulada, sem dados reais.
- Testes CI de catálogo, operações, combos e importação histórica concluídos com sucesso (execução 49288509091).

## Gates restantes — não autorizar produção
- Aplicar em projeto Supabase de homologação e testar JWT, PostgREST, Edge Functions, sessões e interface no navegador.
- Terminar interfaces e permissões específicas de caixa, cozinha, retirada, stock, combos e Marmitex; pedidos públicos, fechamento de pedidos, pagamentos registados e integração financeira.
- Validar mapeamento de utilizadores sem copiar credenciais, backup externo e recuperação.
- Fazer ensaio de migração com snapshot privado e reconciliação de totais, atualizar dados no corte final, manter opção de retorno.
- Auditar RSS 1.0, publicar e redirecionar links antigos somente depois do aceite funcional.


## Atualização — 14/12/2026: QR público e segurança
- Código de caixa, cozinha, Marmitex e resumo financeiro integrado nas telas nativas.
- `cafe_qr_intake_staging.sql`: QR temporário por igreja, revogação, catálogo limitado, fila de solicitações, idempotência e aprovação do caixa.
- Gateway `supabase/functions/cultonexo-cafe-public`: desativado por padrão. Chave de servidor dedicada, origem HTTPS explícita, Turnstile verificado no servidor e erros genéricos.
- `public-cafe.html`: pedidos públicos Café/Marmitex e repetição com o mesmo identificador, sem preço confiado ao navegador.
- Não existe reserva confirmada nem desconto de stock antes de aprovação do caixa. O QR desta fase dura 12h; não substituir os cartazes permanentes antigos sem validar a experiência de uso e o redirecionamento.
- Não há cobrança automática. A aprovação utiliza os procedimentos existentes de preços, stock e capacidade. O cliente recebe uma referência de solicitação, não um comprovativo de pagamento.
- Testes SQL e unitários do gateway aprovados na execução 49308923127; testes de sintaxe e navegador do painel aprovados na execução 49309699675.
- A reconciliação de 16 tabelas/271 registos da cópia privada foi confirmada; repetir no momento do corte.
- A migração continua bloqueada até homologação em Supabase real, tratamento de pedidos históricos em estados ativos, configuração de CAPTCHA e gateway, ensaio de transferência e autorização operacional de corte.

## Configuração da homologação QR (não usar dados reais)
1. Usar projeto dedicado autorizado, aplicar schema e scripts na ordem do workflow de CI. Confirmar que apenas `public` está exposto no Data API; esquemas privados não podem ser expostos.
2. Criar uma chave secreta de servidor com nome `cafe-gateway`; disponibilizar somente nas secrets da Edge Function. Não introduzir no frontend, SQL, repositório, logs ou chat.
3. Configurar `CAFE_SECRET_KEY_NAME=cafe-gateway`, `CAFE_PUBLIC_ORIGIN` com origem HTTPS exata e `CAFE_TURNSTILE_SECRET` com segredo do widget. Manter `CAFE_PUBLIC_ENABLED=false` até validar. A função é pública na rede (verify_jwt=false), mas apenas implementa menu e pedido; não usa JWT do visitante para conceder privilégios.
4. Configurar widget Turnstile para o hostname autorizado, ação cafe_order e limites de tráfego. A proteção por IP precisa ser configurada no ponto de entrada efetivo; CORS não substitui autenticação nem proteção contra abuso. Não ativar o serviço se a origem direta puder contornar os limites definidos.
5. Preencher apenas a URL Supabase, chave publicável, endpoint público, site key Turnstile e indicador de ativação em config.js. Não usar chave privilegiada no cliente.
6. Confirmar testes reais de Auth/JWT, isolamento, segredo de servidor, CAPTCHA, tentativas inválidas, limites, QR rotacionado, indisponibilidade, idempotência, fluxo de caixa, pedido Marmitex, stock e privacidade.
7. Definir retenção dos nomes de recolha, tratamento de solicitações antigas e gestão de cancelamentos. Validar o redirecionamento dos QR antigos e o plano de retorno antes de substituir o app.

## RSS 1.0 — permissões futuras
Nos projetos atuais RG ObraPro, RG Food e CultoNexo, novas tabelas de public e novas funções criadas pelo papel postgres passaram a exigir concessão explícita ao cliente. As ACLs existentes não foram alteradas. As próximas migrações têm de declarar os GRANTs necessários, incluindo service_role quando aplicável; testar com anon/authenticated/service_role e manter RLS ativo. A retirada de EXECUTE de PUBLIC é global apenas para futuras funções criadas por postgres.


## Migração real — preparação privada na base de origem (14/12/2026)
A migração `cultonexo_cafe_private_shadow_import` foi aplicada ao projeto compartilhado atual. O lote está associado à organização existente pelo slug, sem criar novas contas ou copiar senhas. A estrutura temporária `cultonexo_private.cafe_migration_batches`, `cafe_migration_sources`, `cafe_migration_catalog` e `cafe_migration_orders` permanece privada, RLS com política de negação e sem privilégios diretos para anon/authenticated/service_role. Os dados originais continuam a ser a única fonte operacional.

A preparação refere todos os conjuntos de dados do snapshot original, materializa o catálogo e os pedidos históricos, preserva IDs, preços, saldos e estados de pagamento e preparação. Não copia tokens de pagamento, contactos, senhas ou permissões de funcionários para os registos materializados. Conferência bidirecional entre catálogo/pedidos importados e origem sem divergências, verificação de contagens e checksums de todas as fontes bem-sucedida. A cópia não é um backup externo nem constitui publicação em produção.

A execução de CI 49310457327 passou nos testes SQL, gateway e navegador simulados. A configuração SaaS de destino continua vazia e a entrada pública desativada. Não executar o schema SaaS dedicado diretamente sobre o projeto atual: a estrutura existente de identidade, módulos e permissões é distinta. Antes de ativar a migração definitiva, provisionar destino real ou preparar e testar adaptação explícita ao esquema existente. Reconciliar todos os pedidos em estados não terminais com a equipa sem os marcar entregues por suposição. Validar login, perfis, stock, pedidos públicos, integração financeira, recuperação e retorno. Só após aceite operacional, fazer corte coordenado de escrita, transferência final e redirecionamento do app legado.
