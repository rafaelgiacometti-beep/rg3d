# CultoNexo SaaS — Plataforma multi-igreja (preparação)

**Estado:** implementação inicial do produto comercial. Este código ainda não deve receber dados financeiros reais nem ser apresentado como uma plataforma comercial concluída. Foi criado em paralelo ao CultoNexo piloto, à Contagem e ao Lagoinha Café, sem alterações nos sistemas de produção.

## Prévia
Enquanto a infraestrutura nova não estiver ativada:
- Publicação de prévia: https://rafaelgiacometti-beep.github.io/rg3d/cultonexo-saas/?demo=1
- O painel tem quatro igrejas ilustrativas, SEM cadastros reais ou acesso a bases de dados. Apenas a primeira corresponde ao nome da igreja-piloto; as outras são explicitamente **igrejas fictícias**.
- A página normal mostra login desativado até ser configurada a base dedicada. Não coloque credenciais no ecrã de prévia.

## Arquitetura preparada
- Uma aplicação web, responsiva, com PWA e um só login.
- Seletor de igreja, organizações e inscrições por utilizador (multi-tenant).
- Permissões por módulo e níveis de acesso `view`, `edit` e `manage`.
- **Contagem**: um novo módulo integrado (eventos, visitantes, adultos, crianças e voluntários), com RLS, sem importar automaticamente os registos do sistema antigo.
- **Café**: interface de estado da migração; produção antiga continua separada.
- **Financeiro**: interface de estado da migração; sem acesso aos saldos/dízimos existentes.
- **Escalas**: planeado.
- Administração: visualização de membros, atribuição/revogação de permissões e geração de convites de sete dias (na versão ligada à base).
- Convite: token aleatório 256-bit, hash SHA-256 guardado no banco, email verificado, aceitação através de Edge Function e RPC transacional de uso único.
- Reset de palavra-passe e login com Supabase Auth.

## Base de dados / segurança
`sql/schema.sql`: 7 novas tabelas (`cnx_`), políticas de leitura e escrita por igreja (RLS), funções auxiliares em `cnx_private`, log de alterações, convites e RPC `cnx_accept_invite` apenas para a função de serviço.
**Não executar na base atual do Café**. O código foi validado numa transação revertida, mas ainda não existe projeto Supabase dedicado configurado.

`supabase/functions/cultonexo-accept-invite/index.ts`: backend de aceitação de convites. Nunca expor a service role no navegador.
**Não desativar** verificação JWT da função. Definir `CULTONEXO_ALLOWED_ORIGINS` no ambiente secreto da Edge Function.

Os testes transacionais executados em ambiente temporário passaram: isolamento de organizações, ausência de acesso a outra igreja, permissão apenas de leitura, licença de módulo e impedimento de atribuição de permissão noutra igreja. A transação foi revertida após o ensaio. Eles não substituem teste end-to-end do login real.

## Preparação para publicar
1. Confirmar a organização Supabase da RG Group e eventual custo para projeto dedicado.
2. Criar o projeto **cultonexo** (região UE) e aplicar `sql/schema.sql` numa migração versionada.
3. Criar a Edge Function `cultonexo-accept-invite`, mantendo verificação JWT ativa.
4. Configurar Supabase Auth email com confirmação obrigatória, URL do site, URLs de redirecionamento e recuperação.
5. Preencher SOMENTE `supabaseUrl` e `supabasePublishableKey` em `config.js` do projeto novo. Nunca colocar uma chave secreta ali.
6. Preparar um repositório `cultonexo-web` independente (o GitHub conectado ao ChatGPT não disponibiliza ação de criar repositório automaticamente), copiando os ficheiros desta pasta para a raiz.
7. Publicar esse repositório na Cloudflare Pages, sem comando de build (ficheiros estáticos).
8. Quando `cultonexo.com` estiver comprado e sob gestão da Cloudflare, associar o site institucional ao domínio raiz e o painel ao subdomínio `app.cultonexo.com`.
9. Cadastrar a primeira igreja-piloto e utilizador-proprietário através do Supabase, com identidade verificada. Ativar apenas os módulos já testados.
10. Fazer testes e2e em iPhone, Android e computador, incluindo convites, acesso cruzado, alterações de permissões e backups.

## Exemplo de criação da primeira igreja (administrador Supabase)
Execute **somente na base dedicada** após o utilizador proprietário existir em `auth.users`. Substitua o email por um endereço verificado, sem enviar palavra-passe por chat.

```sql
begin;
insert into public.cnx_organizations(slug,name) values
 ('lagoinha-pombal','Lagoinha Pombal');
insert into public.cnx_org_modules(organization_id,module_code,enabled)
select id,module_code,(module_code='contagem')
from public.cnx_organizations
cross join (values('contagem'),('cafe'),('financeiro'),('escalas')) as modules(module_code)
where slug='lagoinha-pombal';
insert into public.cnx_memberships(organization_id,user_id,role,active)
select o.id,u.id,'owner',true
from public.cnx_organizations o
join auth.users u on lower(u.email)=lower('EMAIL_VERIFICADO_DO_PROPRIETARIO')
where o.slug='lagoinha-pombal' and u.email_confirmed_at is not null;
insert into public.cnx_member_modules(organization_id,user_id,module_code,access_level)
select o.id,u.id,'contagem','manage'
from public.cnx_organizations o
join auth.users u on lower(u.email)=lower('EMAIL_VERIFICADO_DO_PROPRIETARIO')
where o.slug='lagoinha-pombal' and u.email_confirmed_at is not null;
commit;
```

Antes de confirmar, verificar se o `insert into cnx_memberships` encontrou uma conta. Se não encontrou, não considerar a igreja ativada.

## Domínio e configuração Cloudflare
- `cultonexo.com`: site público, marketing, preços e contacto (a desenvolver como publicação separada).
- `app.cultonexo.com`: plataforma autenticada preparada nesta pasta.
- Associar o domínio através de **Workers & Pages → projeto → Custom domains** após confirmar a aquisição e os DNS. Não associar o domínio da plataforma diretamente ao repositório RG3D de produção.

## O que falta para o produto comercial
- Projeto Supabase dedicado, autenticação e convites efetivamente ativados com utilizadores autorizados.
- Repositório e publicação Cloudflare independentes.
- Migração multi-igreja de Contagem antiga e Café, com cópias de segurança e plano de retorno.
- Financeiro e Escalas completos, gestão de assinaturas/planos, administração do SaaS.
- Análise legal (RGPD, dados de pertença religiosa, termos e privacidade), testes de restauro de backup e auditoria de segurança.
- Ícones PNG e identidade final para instalação consistente em iOS/Android.

O plano de implementação mantém o **Café e a Contagem existentes intocados** até migração autorizada.
