# Testes da fundação CultoNexo

## Validações técnicas já executadas
- SQL `schema.sql` criado em transação temporária e revertido: 7 tabelas e 14 políticas de RLS.
- Dois utilizadores de teste foram associados temporariamente a duas igrejas distintas.
- Igreja A não leu registos, módulos ou membros da Igreja B.
- A conta com acesso à Contagem apenas para consulta não conseguiu inserir contagens.
- A igreja sem licença do módulo Financeiro não recebeu acesso a ele.
- Um utilizador da Igreja A não conseguiu atribuir permissões à Igreja B.
- Um utilizador sem associação não viu igrejas nem contagens.
- Convite de utilização única: com email previamente confirmado, a primeira aceitação criou associação à igreja e acesso ao módulo; uma segunda tentativa foi recusada. O teste também foi revertido.
- Os testes foram executados com `BEGIN ... ROLLBACK`. Não foram preservados movimentos nem cadastros temporários.

## Testes ainda obrigatórios antes do piloto
- Login real e recuperação de palavra-passe num Supabase dedicado.
- Fluxo de convite de uso único, incluindo email diferente, expirado e já utilizado.
- Verificação de alterações/revogações em tempo real após refresh.
- Contagem concorrente, inserções e auditoria por dois utilizadores.
- Navegação em iPhone, Android e computador.
- Isolamento completo e testes de consultas do Café e Financeiro quando forem migrados.
- Verificação de backups e da sua restauração.

**Estado:** schema e UI em desenvolvimento; estes testes não significam que já exista SaaS em produção.
