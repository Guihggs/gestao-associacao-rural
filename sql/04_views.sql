-- Regras de cálculo num lugar só. Todas as views usam security_invoker (Postgres 15+):
-- quem consulta só enxerga o que as políticas de acesso das tabelas permitem.

-- Serviço com nomes, valor pago, saldo e situação.
create view public.v_servicos with (security_invoker = true) as
select s.*,
  c.nome as cliente_nome, c.telefone as cliente_telefone,
  t.nome as trator_nome, o.nome as operador_nome, ts.nome as tipo_nome, i.nome as implemento_nome,
  coalesce(p.pago,0)::numeric(12,2) as pago,
  greatest(s.valor_total - s.desconto - coalesce(p.pago,0), 0)::numeric(12,2) as saldo,
  case when s.status <> 'realizado' then s.status
       when s.interno or s.valor_total - s.desconto <= 0.009 then 'sem_cobranca'
       when s.valor_total - s.desconto - coalesce(p.pago,0) <= 0.009 then 'pago'
       when coalesce(p.pago,0) > 0 then 'parcial'
       else 'pendente' end as situacao
from public.servicos s
join public.clientes c on c.id = s.cliente_id
left join public.tratores t on t.id = s.trator_id
left join public.operadores o on o.id = s.operador_id
left join public.tipos_servico ts on ts.id = s.tipo_servico_id
left join public.implementos i on i.id = s.implemento_id
left join (select servico_id, sum(valor) pago from public.pagamentos where excluido_em is null and servico_id is not null group by servico_id) p
  on p.servico_id = s.id
where s.excluido_em is null;

-- Mensalidade com valor pago, saldo e situação.
create view public.v_mensalidades with (security_invoker = true) as
select m.*, c.nome as cliente_nome, c.telefone as cliente_telefone,
  coalesce(p.pago,0)::numeric(12,2) as pago,
  greatest(m.valor - coalesce(p.pago,0),0)::numeric(12,2) as saldo,
  case when m.valor - coalesce(p.pago,0) <= 0.009 then 'pago'
       when coalesce(m.vencimento, m.competencia) < current_date then 'atrasado'
       else 'aberto' end as situacao
from public.mensalidades m
join public.clientes c on c.id = m.cliente_id
left join (select mensalidade_id, sum(valor) pago from public.pagamentos where excluido_em is null and mensalidade_id is not null group by mensalidade_id) p
  on p.mensalidade_id = m.id
where m.excluido_em is null;

-- Uma linha por associado e mês, para montar a grade anual.
create view public.v_mensalidades_grade with (security_invoker = true) as
select m.cliente_id, c.nome, c.apelido, c.matricula, c.situacao, c.telefone,
  extract(year from m.competencia)::int as ano, extract(month from m.competencia)::int as mes,
  m.id as mensalidade_id, m.valor, coalesce(p.pago,0)::numeric(12,2) as pago
from public.mensalidades m
join public.clientes c on c.id = m.cliente_id and c.excluido_em is null
left join (select mensalidade_id, sum(valor) pago from public.pagamentos where excluido_em is null and mensalidade_id is not null group by mensalidade_id) p
  on p.mensalidade_id = m.id
where m.excluido_em is null;

-- Ficha do cliente com totais. O saldo soma serviços e mensalidades.
create view public.v_clientes with (security_invoker = true) as
select c.*,
  case when c.nascimento is not null then extract(year from age(c.nascimento))::int end as idade,
  coalesce(s.qtd,0) as qtd_servicos,
  coalesce(s.horas,0)::numeric(12,2) as horas,
  coalesce(s.faturado,0)::numeric(12,2) as faturado,
  coalesce(s.pago,0)::numeric(12,2) as pago,
  (coalesce(s.saldo,0) + coalesce(m.saldo,0))::numeric(12,2) as saldo,
  s.ultimo_servico,
  s.debito_mais_antigo,
  coalesce(dp.qtd,0) as qtd_dependentes
from public.clientes c
left join (
  select cliente_id, count(*) qtd, sum(horas) horas, sum(valor_total - desconto) faturado, sum(pago) pago, sum(saldo) saldo,
         max(data) ultimo_servico, min(data) filter (where saldo > 0.009) debito_mais_antigo
  from public.v_servicos where status='realizado' group by cliente_id) s on s.cliente_id = c.id
left join (select cliente_id, sum(saldo) saldo from public.v_mensalidades group by cliente_id) m on m.cliente_id = c.id
left join (select cliente_id, count(*) qtd from public.dependentes where excluido_em is null group by cliente_id) dp on dp.cliente_id = c.id
where c.excluido_em is null;

-- Dívida de serviços por faixa de atraso (mensalidades ficam de fora).
create view public.v_devedores with (security_invoker = true) as
select c.id as cliente_id, c.nome, c.telefone,
  sum(s.saldo)::numeric(12,2) as saldo,
  sum(s.saldo) filter (where current_date - s.data <= 30)::numeric(12,2) as ate_30,
  sum(s.saldo) filter (where current_date - s.data between 31 and 60)::numeric(12,2) as de_31_60,
  sum(s.saldo) filter (where current_date - s.data between 61 and 90)::numeric(12,2) as de_61_90,
  sum(s.saldo) filter (where current_date - s.data > 90 or s.data is null)::numeric(12,2) as mais_90,
  count(*) as qtd_servicos,
  min(s.data) as debito_mais_antigo
from public.v_servicos s join public.clientes c on c.id = s.cliente_id
where s.saldo > 0.009 and s.status='realizado'
group by c.id, c.nome, c.telefone;

-- Entradas e saídas por data, para o resultado por trator.
create view public.v_caixa with (security_invoker = true) as
select p.data, 'entrada'::text as tipo,
  case when p.servico_id is not null then 'servico' else 'mensalidade' end as categoria,
  c.nome as descricao, p.valor, s.trator_id, p.id as ref_id, p.data_estimada
from public.pagamentos p
join public.clientes c on c.id = p.cliente_id
left join public.servicos s on s.id = p.servico_id
where p.excluido_em is null
union all
select d.data, 'saida', d.categoria, coalesce(d.descricao, d.categoria), d.valor, d.trator_id, d.id, false
from public.despesas d where d.excluido_em is null;

-- Faturado, recebido, despesas e horas por mês e trator.
create view public.v_resumo_mensal with (security_invoker = true) as
with f as (
  select date_trunc('month', data)::date mes, trator_id,
    sum(valor_total - desconto) faturado, sum(horas) horas, count(*) servicos
  from public.v_servicos where status='realizado' and data is not null group by 1,2
), r as (
  select date_trunc('month', data)::date mes, trator_id, sum(valor) recebido
  from public.v_caixa where tipo='entrada' group by 1,2
), d as (
  select date_trunc('month', data)::date mes, trator_id, sum(valor) despesas
  from public.v_caixa where tipo='saida' group by 1,2
), k as (select mes, trator_id from f union select mes, trator_id from r union select mes, trator_id from d)
select k.mes, k.trator_id, t.nome as trator_nome,
  coalesce(f.faturado,0)::numeric(12,2) faturado, coalesce(f.horas,0)::numeric(12,2) horas, coalesce(f.servicos,0) servicos,
  coalesce(r.recebido,0)::numeric(12,2) recebido, coalesce(d.despesas,0)::numeric(12,2) despesas
from k
left join f on f.mes=k.mes and f.trator_id is not distinct from k.trator_id
left join r on r.mes=k.mes and r.trator_id is not distinct from k.trator_id
left join d on d.mes=k.mes and d.trator_id is not distinct from k.trator_id
left join public.tratores t on t.id = k.trator_id;

-- Livro-caixa por conta. Até a última data da planilha antiga, os recebimentos já estão somados
-- em lançamentos mensais; os pagamentos importados só entram um a um depois desse corte.
-- Assim o mesmo dinheiro não é contado duas vezes.
create view public.v_livro_caixa with (security_invoker = true) as
with corte as (
  select
    coalesce((select max(data) from public.caixa_lancamentos where chave_importacao is not null and excluido_em is null and categoria = 'servicos_trator'), '1900-01-01'::date) as servicos,
    coalesce((select max(data) from public.caixa_lancamentos where chave_importacao is not null and excluido_em is null and categoria = 'mensalidades'), '1900-01-01'::date) as mensalidades
)
select 'pagamento'::text as fonte, p.id, p.data,
  coalesce(p.conta, case when p.origem like 'planilha%' then 'caixa' when p.forma = 'dinheiro' then 'caixa' else 'banco' end) as conta,
  'entrada'::text as tipo,
  case when p.servico_id is not null then 'servicos_trator' else 'mensalidades' end as categoria,
  case when p.servico_id is not null then 'Pagamento do serviço #' || p.servico_id else 'Mensalidade' end as descricao,
  c.nome as pessoa, p.valor, false as revisar, null::text as motivo_revisao, p.recebedor as responsavel
from public.pagamentos p
join public.clientes c on c.id = p.cliente_id
cross join corte
where p.excluido_em is null
  and (p.origem not like 'planilha%'
       or (p.servico_id is not null and p.data > corte.servicos)
       or (p.servico_id is null and p.data > corte.mensalidades))
union all
select 'lancamento', l.id, l.data, l.conta, l.tipo, l.categoria, l.descricao, l.fornecedor, l.valor, l.revisar, l.motivo_revisao, l.responsavel
from public.caixa_lancamentos l where l.excluido_em is null
union all
select 'despesa', d.id, d.data, d.conta, 'saida', d.categoria, d.descricao, d.fornecedor, d.valor, d.revisar, d.motivo_revisao, d.responsavel
from public.despesas d where d.excluido_em is null;

-- Saldo atual do banco e do caixa.
create view public.v_saldo_contas with (security_invoker = true) as
with ini as (
  select coalesce(nullif((select valor from public.configuracoes where chave='data_saldo_inicial'),'')::date, '1900-01-01') as data,
         coalesce(nullif((select valor from public.configuracoes where chave='saldo_inicial_banco'),'')::numeric, 0) as banco,
         coalesce(nullif((select valor from public.configuracoes where chave='saldo_inicial_caixa'),'')::numeric, 0) as caixa
)
select k.conta,
  (case when k.conta='banco' then ini.banco else ini.caixa end
   + coalesce(sum(case when l.tipo='entrada' then l.valor else -l.valor end) filter (where l.data >= ini.data), 0))::numeric(12,2) as saldo,
  max(l.data) as ultimo_movimento
from (values ('banco'),('caixa')) k(conta)
cross join ini
left join public.v_livro_caixa l on l.conta = k.conta
group by k.conta, ini.banco, ini.caixa, ini.data;

-- Saltos e sobreposições do horímetro entre serviços seguidos do mesmo trator.
create view public.v_alertas_horimetro with (security_invoker = true) as
select * from (
  select s.id, s.data, s.trator_id, t.nome as trator_nome, c.nome as cliente_nome,
    s.horimetro_inicial, s.horimetro_final,
    lag(s.horimetro_final) over w as final_anterior,
    lag(s.id) over w as servico_anterior_id,
    (s.horimetro_inicial - lag(s.horimetro_final) over w)::numeric(10,2) as diferenca
  from public.servicos s
  join public.tratores t on t.id = s.trator_id
  join public.clientes c on c.id = s.cliente_id
  where s.excluido_em is null and s.horimetro_inicial is not null and s.horimetro_final is not null
  window w as (partition by s.trator_id order by s.data, s.horimetro_inicial, s.id)
) x
where final_anterior is not null and abs(diferenca) > 0.1;

-- Horímetro atual e o da última revisão de cada trator.
create view public.v_manutencao_tratores with (security_invoker = true) as
select t.*,
  (select max(horimetro_final) from public.servicos s where s.trator_id=t.id and s.excluido_em is null) as horimetro_atual,
  coalesce(t.horimetro_ultima_revisao,
    (select max(horimetro) from public.manutencoes m where m.trator_id=t.id and m.excluido_em is null)) as ultima_revisao
from public.tratores t where t.excluido_em is null;
