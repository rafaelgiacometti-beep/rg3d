# CultoNexo — Plano de desenvolvimento

## Visão do produto
Uma plataforma comercial de gestão para igrejas, vendida por subscrição e por módulo.
Marca de trabalho escolhida: **CultoNexo**, identidade azul-marinho, azul elétrico e turquesa, by RG Group.
Validar disponibilidade de marca e domínio antes do registo e da publicação comercial.

## Etapa 1 — Painel piloto (feito)
- [x] Página própria em /rg3d/cultonexo/ sem alterar sistemas existentes
- [x] Acesso à Contagem de Cultos da Lagoinha Pombal
- [x] Acesso ao Café por área (Cliente, Caixa, Cozinha, Administração, Retirada)
- [x] Financeiro e Escalas identificados como módulos futuros
- [x] Layout responsivo, marca inicial, manifest PWA e instalação orientada
- [x] Mensagem explícita: o piloto não fornece sessão única ou dados agregados
- [ ] Confirmar funcionamento no iPhone, Android e computador com os utilizadores
- [ ] Aprovar logótipo vetorial final e ícones PNG para Android/iOS

## Etapa 2 — Autenticação e multi-igreja (antes de vender)
- [ ] Criar backend comercial separado dos dados do Café/Contagem existentes
- [ ] Entidades: organizações, utilizadores, afiliações, papéis, planos, licenças de módulos, auditoria
- [ ] Autenticação individual e recuperação de acesso
- [ ] Isolamento multi-tenant por igreja (RLS por organization_id em todas as consultas)
- [ ] Perfis: proprietário/gestor da igreja, administrador, financeiro, responsável de módulo, operador
- [ ] Gestão de assinaturas e ativação independente de Contagem/Café
- [ ] Testes automáticos que provem ausência de acesso entre igrejas
- [ ] Política de privacidade, termos de utilização, retenção de dados e cópias de segurança

## Etapa 3 — Integração real dos módulos
- [ ] Inventariar campos e permissões do projeto Contagem
- [ ] Inventariar campos e permissões do projeto Café
- [ ] Criar interfaces de integração, sem partilhar credenciais de administração
- [ ] Definir modo de migração do piloto com backup, validação e retorno seguro
- [ ] Painel com dados reais dos módulos contratados, sem métricas fictícias
- [ ] Relatórios exportáveis por igreja

## Novo marco — Financeiro demonstrativo (não integra dados de produção)
- [x] Protótipo navegável de entradas, despesas, transferências e saldos Caixa/Banco
- [x] Cálculos validados com testes em cêntimos, sem receitas duplicadas em depósitos
- [x] Conferência de caixa e comparação de saldos (somente informativa)
- [x] Resumo semanal e mensal + exportação CSV fictícia
- [x] Integração no painel CultoNexo, explicitamente marcada como DEMONSTRAÇÃO
- [ ] Autenticação, permissões, RLS multi-igreja e persistência segura
- [ ] Aprovações, comprovativos, conciliação bancária e integração real do Café

## Etapa 4 — Outros módulos
- [ ] Financeiro/Dízimos: entrevistar responsáveis e validar fluxo de entradas/saídas
- [ ] Financeiro: permissões, conciliação, anexos, aprovações, auditoria
- [ ] Escalas: ministérios, voluntários, disponibilidade, confirmações, substituições

## Etapa 5 — Android e distribuição
- [ ] Rever requisitos técnicos e política vigente da Google Play
- [ ] Registar conta Play Console
- [ ] Domínio próprio e verificação de associação ao pacote Android
- [ ] PWA/TWA ou outra embalagem Android, com ícone e nome definitivos
- [ ] Testes e verificações de identidade solicitados pela Google
- [ ] Publicação e processo de atualizações

## Restrições de segurança
- Nenhuma migração de dados ou alteração na produção de Contagem e Café sem backup e aprovação.
- Nunca embutir service_role, palavras-passe, códigos administrativos ou dados financeiros no frontend.
- Não apresentar a versão 1.0 piloto como um SaaS multi-igreja em produção.
- Igrejas diferentes nunca podem consultar, inferir ou exportar dados de outras igrejas.
- Dados sobre dízimos/ofertas e pertença religiosa merecem avaliação jurídica e minimização rigorosa.

## Endereços existentes
- Painel piloto: https://rafaelgiacometti-beep.github.io/rg3d/cultonexo/
- Contagem: https://rafaelgiacometti-beep.github.io/rg3d/lagoinha-contagem/
- Café: https://lagoinhapombalcafe.github.io/
