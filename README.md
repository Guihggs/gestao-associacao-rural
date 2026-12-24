# Gestão financeira de uma associação rural: o banco de dados

Uma associação rural aluga tratores com operador, cobra mensalidades e controla o próprio caixa. Este projeto é o banco PostgreSQL que substituiu as planilhas desse controle: 17 tabelas, 11 views, permissões por linha e auditoria.

É a versão pública e reduzida de um sistema em uso. **Todos os dados são fictícios**, gerados por [um script](dados/gerar_dados.py). Nomes, telefones, preços, quantidades e saldos foram inventados e não representam a associação real.

## O que o banco responde

- Quem está devendo, quanto e há quanto tempo?
- Quanto cada trator faturou, recebeu e gastou por mês?
- Qual é o saldo do banco e do caixa hoje, ou em qualquer data passada?
- Onde o horímetro anotado não bate com o serviço anterior?
- Quem alterou este registro, quando, e o que havia antes?

## Como rodar

Precisa de PostgreSQL 15 ou mais novo (testado no 16), `psql` e `bash`. Use um banco vazio e um usuário administrador, porque o script cria papéis e extensão.

```bash
createdb associacao
DATABASE_URL=postgresql://postgres@localhost:5432/associacao bash carregar.sh
```

O script cria o esquema, carrega os dados, simula alguns lançamentos e roda 30 verificações.

| Pasta | Conteúdo |
| --- | --- |
| `sql/` | Esquema, na ordem de execução |
| `dados/` | Gerador em Python, CSVs prontos, contas de exemplo e uso simulado |
| `testes/` | Verificações de regras, permissões e auditoria |

Para gerar os CSVs de novo: `python3 dados/gerar_dados.py`. A semente é fixa, então o resultado é sempre o mesmo.

## Modelo relacional

```mermaid
erDiagram
    clientes ||--o{ servicos : contrata
    clientes ||--o{ mensalidades : deve
    clientes ||--o{ pagamentos : faz
    clientes ||--o{ dependentes : tem
    clientes ||--o{ sugestoes_unificacao : "pode repetir"
    servicos |o--o{ pagamentos : "quitado por"
    mensalidades |o--o{ pagamentos : "quitada por"
    tratores |o--o{ servicos : executa
    operadores |o--o{ servicos : opera
    implementos |o--o{ servicos : usa
    tipos_servico |o--o{ servicos : classifica
    tipos_servico ||--o{ precos : "tem preço"
    tratores |o--o{ precos : "preço próprio"
    tratores |o--o{ despesas : gera
    tratores ||--o{ manutencoes : recebe
```

Fora do diagrama, por não terem ligação com essas tabelas: `caixa_lancamentos`, `configuracoes`, `perfis`, `auditoria` e a `auth.users` de login.

Decisões principais:

- **O saldo não é gravado.** Ele é calculado a partir dos pagamentos, então aceita pagamento parcial e parcelado sem ficar desatualizado.
- **O preço tem histórico.** Cada reajuste é uma linha nova com `vigente_desde`. O serviço guarda o valor cobrado na época.
- **Excluir é marcar.** A linha recebe `excluido_em`, some das views e pode ser restaurada.
- **Dado duvidoso entra sinalizado.** `revisar` e `motivo_revisao` apontam o problema, em vez de o registro ser corrigido ou descartado em silêncio.

## Views

| View | Para que serve |
| --- | --- |
| `v_servicos`, `v_mensalidades` | Cada cobrança com valor pago, saldo e situação |
| `v_mensalidades_grade` | Uma linha por associado e mês, para a grade anual |
| `v_clientes` | Ficha com totais; o saldo soma serviços e mensalidades |
| `v_devedores` | Dívida de serviços por faixa de atraso: 30, 60, 90 dias ou mais |
| `v_caixa`, `v_resumo_mensal` | Entradas e saídas; resultado por mês e trator |
| `v_livro_caixa`, `v_saldo_contas` | Extrato e saldo do banco e do caixa |
| `v_alertas_horimetro` | Saltos e sobreposições entre serviços seguidos, com `lag()` |
| `v_manutencao_tratores` | Horímetro atual e o da última revisão |

### O caso mais delicado: não contar o mesmo dinheiro duas vezes

As planilhas antigas registravam o mesmo recebimento em dois lugares: um a um, no controle de serviços, e somado por mês, no controle financeiro. Somar as duas fontes dobraria a receita.

A `v_livro_caixa` calcula, por categoria, a última data coberta pelos totais mensais. Até essa data vale o total do mês. Depois dela, cada pagamento entra individualmente. Se outro mês de totais for importado, o corte avança sozinho. Um teste confere que a soma do livro-caixa é igual à soma dos pagamentos.

### Exemplo: resultado por trator em 2026

```sql
select trator_nome, sum(horas) as horas, sum(faturado) as faturado,
       sum(recebido) as recebido, sum(despesas) as despesas
from v_resumo_mensal
where mes >= '2026-01-01' and trator_id is not null
group by trator_nome order by faturado desc;
```

| trator_nome | horas | faturado | recebido | despesas |
| --- | --- | --- | --- | --- |
| Trator Verde | 412.90 | 67286.07 | 51481.26 | 20661.43 |
| Trator Azul | 387.10 | 63223.40 | 47113.89 | 19808.79 |
| Trator Laranja | 231.80 | 37584.76 | 31091.28 | 12998.38 |

## Permissões

As regras ficam no banco, com Row Level Security, e valem para qualquer caminho de acesso, não só para a tela. As views usam `security_invoker`, então respeitam as permissões de quem consulta.

| | Sem login | Conta não liberada | Operador | Tesoureiro | Admin |
| --- | --- | --- | --- | --- | --- |
| Ler cadastros e movimento | não | não | sim | sim | sim |
| Incluir serviços e clientes | não | não | sim | sim | sim |
| Incluir pagamentos, despesas e demais tabelas | não | não | não | sim | sim |
| Alterar e excluir (lógico) | não | não | não | sim | sim |
| Apagar de vez | não | não | não | não | sim |
| Mudar configurações, papéis e liberar contas | não | não | não | não | sim |
| Ler a auditoria | não | não | não | não | sim |

A primeira conta criada vira admin. As demais entram bloqueadas até um admin liberar.

## Auditoria

Um gatilho em 14 tabelas grava quem fez, quando, e a linha inteira antes e depois, em `jsonb`. Exclusão lógica e restauração aparecem com nome próprio. Nem o admin altera ou apaga esse histórico pela API.

Para ver só o que mudou em cada alteração:

```sql
select a.usuario_email, a.tabela, a.acao, d.key as campo, a.antes->>d.key as de, d.value as para
from auditoria a, jsonb_each_text(a.depois) d
where a.antes->>d.key is distinct from d.value
  and a.acao = 'UPDATE' and d.key <> 'atualizado_em'
order by a.id;
```

| usuario_email | tabela | acao | campo | de | para |
| --- | --- | --- | --- | --- | --- |
| tesouraria@example.com | servicos | UPDATE | desconto | 0.00 | 20.00 |
| tesouraria@example.com | servicos | UPDATE | desconto_motivo |  | Pagamento à vista |
| admin@example.com | configuracoes | UPDATE | valor | 35.00 | 38.00 |

A carga inicial não é auditada linha a linha. Esse atalho só funciona sem usuário logado, e um teste confere isso.

## O que ficou diferente do sistema original

- Só o banco está aqui. O site e as rotinas de importação das planilhas ficaram de fora.
- Documentos, endereço e outros dados pessoais da ficha de filiação nem existem neste esquema.
- As migrações foram reunidas em arquivos por assunto.
- Contas novas entram bloqueadas, e a auditoria também cobre perfis, configurações e preços.

## Limites conhecidos

- O esquema foi feito para o Supabase, mas esta versão foi testada só em PostgreSQL comum. `sql/00_ambiente_local.sql` imita o login do Supabase e não deve ser usado lá.
- As faixas de `v_devedores` usam a data de hoje. Como os dados param em 20/12/2026, a dívida "envelhece" com o tempo.
- O banco não impede que um pagamento aponte para um cliente diferente do cliente do serviço. Quem garante isso é a tela.

## Autor

Guilherme Alves · [github.com/Guihggs](https://github.com/Guihggs)
