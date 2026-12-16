# RG Group — administração central

Decisão do proprietário, 2026-12-16: a identidade oficial de Super Admin de CultoNexo, RG ObraPro e RG Food é **rggroup.sistemas@gmail.com**.

## Estado verificado
- RG ObraPro: identidade confirmada e único administrador ativo em `rg_private.platform_admins`.
- RG Food: identidade confirmada e único administrador ativo em `rgfood.superadmins`.
- CultoNexo: conta ainda não existe no Auth do projeto atual; `public.cn_platform_admins` permanece sem administrador até convite e verificação.

## Provisionamento CultoNexo
1. No Supabase Auth do projeto Lagoinha Café/CultoNexo, convidar a conta oficial e aguardar a aceitação pelo proprietário. Não criar uma palavra-passe conhecida por terceiros.
2. Após confirmação do e-mail pelo proprietário, executar como operador confiável, no SQL Editor:

```sql
insert into public.cn_platform_admins(user_id)
select id from auth.users
where lower(email) = 'rggroup.sistemas@gmail.com'
  and email_confirmed_at is not null
on conflict (user_id) do nothing;
```

3. Verificar a associação do UUID à conta, testar login e autorização, ativar MFA e confirmar funcionamento. Não promover contas automaticamente a partir de dados enviados pelo cliente.

## Central RG Group (arquitetura proposta)
Um painel administrativo para selecionar produto, empresa/igreja/restaurante e gerir módulos, licenças, avaliações e permissões. Os bancos continuam independentes. A identidade única deve ser autenticada por um provedor de identidade confiável; o backend de cada produto valida a identidade e a autorização. Não partilhar tokens de um projeto com outro nem incluir chaves secretas no frontend. Manter auditoria e menor privilégio, exigindo MFA para operações privilegiadas. Acesso à administração de contratos não implica acesso automático a dados pastorais, financeiros ou operacionais dos clientes.

O e-mail comum não equivale a uma sessão única; SSO e painel central ainda precisam de implementação e teste. Não alterar operações em produção para publicar uma interface não validada.
