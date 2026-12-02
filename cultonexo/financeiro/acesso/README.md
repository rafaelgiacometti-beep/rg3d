# CultoNexo Financeiro — Acesso restrito (piloto)

## Estado em 02/12/2026
A **fundação real** do Financeiro está na base Supabase existente **ivqcdpavtqwquwlntvkv**, mas em **tabelas novas e isoladas** com prefixo `cn_`. Nenhuma tabela de Contagem ou Café foi modificada. O frontend neste diretório é para testes de acesso individual e lançamentos autorizados, **não para substituição da contabilidade atual**.

## Endereços
- Painel CultoNexo: https://rafaelgiacometti-beep.github.io/rg3d/cultonexo/
- Demo financeira (sem login, sem persistência): https://rafaelgiacometti-beep.github.io/rg3d/cultonexo/financeiro/
- Acesso restrito (Supabase Auth + RLS): https://rafaelgiacometti-beep.github.io/rg3d/cultonexo/financeiro/acesso/

## Estrutura instalada
- `public.cn_organizations`: igrejas/organizações isoladas.
- `public.cn_memberships`: associação entre pessoa e igreja, com papel `pastor` ou `financeiro`.
- `public.cn_accounts`: Caixa e Banco, com saldo inicial configurado por administrador (começa em zero).
- `public.cn_entries`: registos de entradas, despesas e transferências internas; **somente inserção**.
- `public.cn_cash_checks`: conferências físicas do saldo do Caixa.
- Políticas RLS para **ver, inserir e nunca editar/apagar** movimentos só da própria igreja. Não há atribuição pública de papéis.
- Trigger de saída/transferência verifica saldo disponível com proteção contra operações concorrentes (advisory locks).
- Dados financeiros existentes: **nenhum**. Não existem utilizadores atribuídos neste momento.

## Como permitir acesso a uma pessoa autorizada
1. O administrador deve confirmar a identidade e obter consentimento/autorizações internas.
2. Criar uma conta pelo painel **Supabase → Authentication → Users → Add user / Invite user** no projeto acima, se ainda não existir. Não partilhar passwords no chat ou no repositório.
3. Depois de confirmar o endereço de email e a função aprovada, executar pelo **SQL Editor**, com uma conta administradora Supabase, substituindo `EMAIL_CONFIRMADO` e `financeiro` ou `pastor`:

```sql
insert into public.cn_memberships(organization_id,user_id,role,active)
select o.id,u.id,'financeiro',true
from public.cn_organizations o
join auth.users u on lower(u.email)=lower('EMAIL_CONFIRMADO')
where o.name='Lagoinha Pombal'
on conflict (organization_id,user_id)
do update set role=excluded.role,active=true;
```

O SQL Editor só poderá criar a associação se **o email existir** em Auth. Não se permite autoinscrição na área financeira. Repita para o Pastor, usando `pastor`. Evite reutilizar códigos partilhados da Diaconia como palavra-passe.

## Operações disponíveis no piloto restrito
- Login individual e consulta apenas das igrejas em que o utilizador tem associação ativa.
- Escolha da igreja (quando a conta tiver mais de uma associação).
- Entradas, despesas por categoria/ministério/estabelecimento e transferências entre Caixa e Banco.
- Saldo acumulado de cada conta, com abertura em zero até configurar valores reais.
- Contagem física do Caixa (não altera o saldo calculado).
- Resumo semanal/mensal e exportação CSV.
- Logout local.
- Não existem funções para criação de igrejas/membros pelo utilizador, nem edição/eliminação de lançamentos.

## Limites que impedem uso contabilístico oficial
- Os **saldos iniciais de Caixa/Banco não foram confirmados** pela responsável.
- Ainda não existem aprovação da despesa, reversões/estornos, anexos privados, gestão de documentos ou conciliação de extrato.
- A autorização da contabilidade para acesso continua por definir.
- Não há integração automática com Café, nem ingestão histórica da folha Excel.
- Relatórios devem ser conferidos com documentos originais.
- Sem um mecanismo de estorno auditável, **não introduzir movimentos reais operacionais**: usar dados de teste autorizados apenas após garantir estratégia de limpeza/migração apropriada.
- Cada igreja deve usar identidade e permissões próprias: a permissão deriva de `cn_memberships`, **nunca** de metadados editáveis no cliente.
- Este projeto partilha a infraestrutura Supabase com a aplicação do Café, mas **não os dados nem as tabelas**.
- Antes da exploração comercial, recomenda-se um projeto Supabase dedicado ao CultoNexo, backup, política de retenção e auditoria de segurança independente.

## Migrações e segurança
- SQL original: [foundation_v1.sql](./sql/foundation_v1.sql).
- Correção de bloqueio transacional: [guard_lock_v2.sql](./sql/guard_lock_v2.sql).
- As migrações já foram aplicadas à base; **não executar novamente** sem procedimento de versionamento/revisão.

## Testes efetuados
- Foram simuladas duas organizações e dois utilizadores em transação SQL revertida com `ROLLBACK`.
- Confirmado: membro A vê só a igreja A, membro B não vê movimentos de A, utilizador sem associação não vê nada; lançamento em outra organização bloqueado e saída superior ao saldo bloqueada.
- Após rollback: **1 organização, 0 associados, 2 contas, 0 lançamentos**.
- Os testes SQL e verificações de RLS não substituem um ensaio real no telemóvel com utilizadores autorizados.

## Notas de implementação
- Backend usa o mesmo projeto Supabase em que o Café já utiliza Auth, mas a interface Financeiro só lê tabelas `cn_`.
- Chave `sb_publishable` no navegador é pública, nunca usar `service_role` nem qualquer segredo no cliente.
- A autenticação usa `@supabase/supabase-js@2.95.0`, versão fixada como na aplicação Café.
- Só existe um tipo de conta Banco por igreja na primeira versão, sujeito a expansão conforme requisitos confirmados.
