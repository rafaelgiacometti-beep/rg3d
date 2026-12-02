# CultoNexo — Requisitos do módulo Financeiro / Dízimos
**Estado:** levantamento inicial, sujeito a validação com responsável financeiro.  
**Origem:** respostas recebidas da responsável do financeiro da Lagoinha Pombal ao questionário de 25 perguntas.  
**Objetivo:** refletir a rotina atual, sem presumir funcionalidades, decisões ou procedimentos que não foram confirmados.

## 1. Processo atual confirmado

### Receitas, ofertas e dízimos
- A diaconia faz a contagem durante o culto e a informação é registada em **ata de culto**.
- A contagem é realizada por **duas pessoas de confiança do Pastor**.
- A **contabilidade faz a conferência**.
- Na planilha Excel, as entradas são separadas por categorias e pela nomenclatura da forma de recebimento (p.ex. dinheiro, MB WAY ou transferência, conforme questionário).
- **Não é necessário identificar os contribuintes** individualmente.
- Os valores recebidos em espécie **nem sempre são depositados**: ocasionalmente são utilizados diretamente na compra de suprimentos.
- Quando acontece um depósito, isso é indicado na planilha.

### Despesas, documentos e reembolsos
- Despesa é registada com **nome da despesa**, **estabelecimento/local da compra** e **ministério** a que corresponde.
- Existem categorias de despesas (a resposta afirma “sim”, mas não descreve a lista completa).
- A autorização de despesa cabe ao **Pastor ou à contabilidade**.
- As faturas, notas e comprovativos são **arquivados**.
- Compromissos e pagamentos futuros são controlados **na planilha**.
- Reembolso acontece mediante nota/comprovativo e conferência da responsável, quando o gasto foi conversado previamente.

### Controlo e relatórios
- Ferramenta atual: **Excel**.
- Atualização: **semanal**.
- Conferência do valor disponível: **contagem física**.
- Existe separação na planilha entre **caixa e banco**.
- Para o Café, a resposta “sim, no valor final” indica registo por montante final; a periodicidade e a composição deste valor devem ser confirmadas antes de automatizar.
- Pastor recebe **resumo semanal enxuto**.
- No fim do mês, é partilhada a **planilha geral**.
- Principal indicador solicitado: **total em caixa**.
- Acesso às informações financeiras: **somente Financeiro e Pastor**, segundo a resposta.
- Maior trabalho mencionado: **conferir a planilha com o extrato bancário**.
- Outra dificuldade: **acertos e documentação/nota dos ministérios**.

## 2. Fluxos propostos para a primeira versão (inferência de produto, não confirmado como procedimento atual)

### Fluxo A — Registo das receitas do culto
1. Registar data, culto/evento, total por categoria, forma de recebimento e observação.
2. Opcionalmente anexar ou referenciar a ata de culto.
3. Guardar os dois conferentes da contagem **somente se forem necessários operacionalmente**; a responsável confirmou que duas pessoas participam, mas não pediu identificação dentro do sistema.
4. Submeter para conferência da contabilidade, se esta pessoa tiver acesso autorizado.
5. Registar **uma única entrada financeira por recebimento**; uma transferência posterior do caixa para o banco é movimentação interna, não nova receita.

### Fluxo B — Dinheiro recebido e usado em compras
- Entrada do culto em espécie: aumentar o saldo do caixa.
- Compra de suprimento paga em espécie: lançar **saída do caixa**, vinculada ao comprovativo e ministério.
- Depósito do que sobrou: lançar **transferência interna** (caixa → banco), sem aumentar receitas.
- Indicador do painel: **Saldo inicial + entradas − saídas − depósitos para banco + levantamentos do banco = saldo final do caixa**.
- Permitir lançar uma **contagem física do caixa** e sinalizar diferença contra o saldo calculado, em vez de alterar o valor silenciosamente.

### Fluxo C — Despesas e reembolsos
- Registar despesa, estabelecimento, ministério, categoria, data, valor, meio de pagamento, comprovativo e estado.
- Estados a validar: rascunho → pendente de autorização → autorizada → paga/reembolsada → conferida.
- Preservar registos de quem autorizou, de quem pagou e de alterações posteriores.
- O reembolso é saída apenas no momento da liquidação; evitar contá-lo duas vezes como despesa e reembolso.

### Fluxo D — Banco e conciliação
- Mostrar saldo do banco e do caixa **separadamente**.
- Identificar transações ainda não conciliadas e permitir confrontá-las com o extrato.
- Prever importação CSV do banco numa fase posterior, após identificar os formatos realmente utilizados.
- Transferências internas entre caixa e banco não alteram a receita nem a despesa da igreja.

### Fluxo E — Café
- Recolher **montante final agregado** enviado pelo Café, conforme a informação atual, mas **não ativar integração automática** até confirmar:
  - se o valor é faturação bruta, receita líquida, valor em caixa ou lucro;
  - a periodicidade de fecho;
  - se despesas e vendas do Café já foram lançadas diretamente noutra categoria.
- Evitar lançar duas vezes as mesmas vendas/despesas.

### Fluxo F — Relatórios
- **Semanal, curto, para o Pastor:** saldo inicial, entradas, saídas, depósitos/transferências, saldo final em caixa e banco, divergências e pendências documentais.
- **Mensal, completo:** lista exportável de movimentos, categorias, ministérios, comprovativos, estado de conciliação e totais.
- Preferir exportação Excel/CSV e eventual PDF, sem pressupor substituição imediata da planilha atual.

## 3. Ecrãs propostos no CultoNexo
1. **Painel Financeiro:** saldo físico em caixa, saldo bancário, entradas e saídas do período, pendências.
2. **Lançar entrada:** ofertas/dízimos por categoria, forma de recebimento, origem/ata.
3. **Lançar despesa:** estabelecimento, ministério, comprovativo, autorização, pagamento.
4. **Movimentos internos:** depósito (caixa → banco), levantamento (banco → caixa).
5. **Conferência:** contagem física do caixa, conciliação com extrato, divergências.
6. **Relatórios:** resumo semanal e planilha mensal exportável.
7. **Gestão:** ministérios, categorias, permissões e trilho de auditoria.

## 4. Modelo de dados conceptual — não migrar ainda
- organizations / churches (cada igreja isolada)
- finance_accounts (caixa, banco, e outras contas aprovadas)
- finance_categories (dízimos, ofertas, missões, despesas, etc., configuráveis)
- finance_ministries (ministérios por igreja)
- finance_transactions (entrada, saída, transferência; valor, data, categoria, conta, forma, notas, vínculo à ata ou documento)
- finance_transaction_attachments (comprovativos com acesso privado)
- finance_approvals (quem aprovou e quando)
- finance_reconciliations (conferência com banco e caixa)
- finance_cash_counts (contagens físicas, diferenças e justificações)
- finance_audit_log (alterações, anulamentos, utilizador, data/hora)
- finance_reports (modelos/preferências de relatório)
- Todas as entidades operacionais devem possuir organization_id e políticas RLS estritas.

**Regras críticas:** não guardar identidade do dizimista se não for necessária; não expor dados financeiros sem autorização; não armazenar documentos em buckets públicos; não guardar segredos no navegador; evitar alterar/lancar valores silenciosamente; correções via estorno/registo auditável.

## 5. Pontos a confirmar com a responsável financeira
1. **Caixa e banco:** há uma única conta bancária? Existe saldo inicial mensal e como é registado?
2. **Conciliação:** qual o formato do extrato e como são tratadas diferenças entre Excel e banco?
3. **Café:** “valor final” quer dizer total das vendas, saldo líquido do Café ou dinheiro entregue ao financeiro? Com que frequência é lançado?
4. **Conferência e acesso:** a contabilidade precisa de consultar/validar diretamente na aplicação ou continuará a conferir documentos externamente? A resposta limita a visibilidade ao Financeiro e Pastor.
5. **Comprovativos:** estão em papel ou digitalizados? Gostariam de fotografar e anexar no momento do lançamento?
6. **Relatório semanal:** quais os campos exatos e modelo do resumo do Pastor? É possível partilhar um exemplo **sem dados pessoais**?
7. **Despesas:** lista real de ministérios e categorias, e o que significa precisamente “acertos dos ministérios de nota”.
8. **Reembolsos:** como é registado hoje o compromisso antes do pagamento?
9. **Pergunta 25:** ficou sem resposta; abrir espaço para funcionalidades indispensáveis.

## 6. Prioridade recomendada
**MVP financeiro:** contas caixa/banco + entradas por categoria + despesas por ministério + comprovativos + transferências internas + conferência do caixa + exportação semanal/mensal + controlos de acesso e auditoria.

**Depois:** conciliação automática por importação, dashboards avançados, integração automática do Café, fluxos de aprovação e gestão de pagamentos recorrentes.

## 7. Estado de implementação
**Este documento é especificação de requisitos. O módulo financeiro ainda não foi construído ou ligado a dados reais.** Manter as atuais ferramentas da igreja intactas até aprovação de protótipo, testes e estratégia de migração com cópia de segurança.

## 8. Progresso de implementação (demonstração)
Foi criado um protótipo funcional em [financeiro/](financeiro/), publicado apenas como simulação com valores fictícios. Permite testar entradas, saídas, transferências entre Caixa e Banco, conferência informativa, resumos semanal/mensal e exportação CSV. Os lançamentos vivem somente na memória do navegador e desaparecem ao atualizar. **Ainda não está pronto para gerir o financeiro real da igreja**: falta autenticação, controlo de permissões, dados isolados por igreja, persistência auditável, arquivo de comprovativos e validação dos processos de aprovação.
