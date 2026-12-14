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
