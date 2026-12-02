# CultoNexo · Financeiro (protótipo funcional, versão 0.1)

**Atenção: esta pasta é exclusivamente uma demonstração.** Não inserir números reais, dados pessoais, identificação de contribuintes, credenciais ou comprovativos. Não existe autenticação, servidor, base de dados nem persistência. Os movimentos fictícios e os lançamentos simulados existem apenas em memória durante a visita ao separador.

## Endereço
https://rafaelgiacometti-beep.github.io/rg3d/cultonexo/financeiro/

## Operações demonstráveis
- **Entrada:** receber oferta/dízimo/outra categoria em Caixa ou Banco, sem identificação do contribuinte.
- **Saída:** guardar categoria, ministério, estabelecimento, montante, conta de pagamento e referência.
- **Transferência interna:** mover dinheiro entre Caixa e Banco, sem duplicar a receita.
- **Saldo:** calcular por conta em cêntimos; impedir saída/transferência com saldo disponível insuficiente na data selecionada.
- **Conferência:** comparar a contagem física do Caixa ou o saldo no extrato contra os saldos calculados, sem os alterar.
- **Resumo:** semanal e mensal (entradas, despesas, transferências e saldos).
- **CSV:** exportar somente dados fictícios da simulação; as células de texto são protegidas contra fórmulas CSV maliciosas.
- **Reset:** repor valores fictícios; atualizar a página também apaga lançamentos não persistidos.
- **Responsividade:** ecrã reduzido, tablet e desktop.

## Fórmulas
- Caixa = entradas em dinheiro − despesas pagas em dinheiro − depósitos para Banco + levantamentos do Banco
- Banco = entradas bancárias − despesas bancárias + depósitos recebidos do Caixa − levantamentos para Caixa
- Receita = soma de ENTRADAS; Despesa = soma de SAÍDAS; TRANSFERÊNCIA não entra em receitas/despesas.
- Resultado de período = receitas − despesas (não representa automaticamente o saldo físico).
- Os saldos apresentados são cumulativos desde zero no simulador; num sistema real será preciso registar saldos iniciais verificados.

## Testar o núcleo de cálculos
Com Node.js, a partir da pasta financeiro:

```bash
node -e "require('./ledger.js'); require('./testes-ledger.js')"
```

Não depende de bibliotecas externas.

## Limites e requisitos para produção
- Autenticação individual de Financeiro e Pastor, com autorização explícita de quem pode consultar ou conferir.
- Base de dados de uma igreja separada da de outras, com políticas de segurança por organização.
- Registos auditáveis de autorizações, mudanças e estornos; sem apagamento silencioso de movimentos.
- Anexos privados, gestão de documentos e comprovativos.
- Saldos iniciais, movimentos pendentes, fechos, reconciliação bancária e importação de extratos.
- Validação do processo de aprovação real (Pastor/contabilidade) e reembolsos.
- Integração do Café apenas depois de confirmar se o montante final é bruto, líquido ou numerário entregue.
- Política de privacidade, backups, testes de isolamento e conformidade legal.
- **Não publicar como aplicação financeira de produção nem usar para prestar contas** antes dessas etapas.

## Fonte de requisitos
Ver [../REQUISITOS_FINANCEIRO.md](../REQUISITOS_FINANCEIRO.md) para as respostas da responsável financeira e requisitos propostos. Não foi necessário obter a planilha Excel nesta fase.
