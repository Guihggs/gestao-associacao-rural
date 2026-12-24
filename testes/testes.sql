-- Confere regras de negócio, permissões e auditoria. Qualquer falha interrompe com erro.
-- Tudo roda numa transação desfeita no final: o banco fica como estava.
begin;

create function pg_temp.confere(p_nome text, p_ok boolean) returns void language plpgsql as $$
begin
  if p_ok is not true then raise exception 'FALHOU: %', p_nome; end if;
  raise warning 'ok  %', p_nome;
end $$;

-- Executa um comando e diz se foi barrado por falta de permissão
create function pg_temp.barrado(p_sql text) returns boolean language plpgsql as $$
begin
  execute p_sql;
  return false;
exception when insufficient_privilege then return true;
end $$;

create function pg_temp.linhas(p_sql text) returns bigint language plpgsql as $$
declare n bigint;
begin execute p_sql; get diagnostics n = row_count; return n; end $$;

create function pg_temp.entrar(p_n int) returns void language sql as $$
  select set_config('request.jwt.claim.sub', '00000000-0000-4000-8000-00000000000' || p_n, true)
$$;

-- ============ REGRAS DE NEGÓCIO ============
select pg_temp.confere('livro-caixa soma cada recebimento uma única vez',
  (select sum(valor) from v_livro_caixa where categoria in ('servicos_trator','mensalidades'))
  = (select sum(valor) from pagamentos where excluido_em is null));
select pg_temp.confere('há pagamentos importados antes e depois do corte da planilha',
  (select count(*) filter (where data <= '2025-12-31') > 0 and count(*) filter (where data > '2025-12-31') > 0
   from pagamentos where origem like 'planilha%'));
select pg_temp.confere('transferências entre contas se anulam',
  (select sum(case tipo when 'entrada' then valor else -valor end) from caixa_lancamentos where categoria = 'transferencia') = 0);
select pg_temp.confere('saldo atual = saldo inicial + entradas - saídas',
  (select sum(saldo) from v_saldo_contas) = 23000 + (select sum(case tipo when 'entrada' then valor else -valor end) from v_livro_caixa));
select pg_temp.confere('saldo numa data futura = saldo atual',
  (select sum(saldo) from saldo_contas_em('2027-01-31')) = (select sum(saldo) from v_saldo_contas));
select pg_temp.confere('preço cobrado = preço vigente na data, inclusive após o reajuste',
  not exists (select 1 from servicos where valor_unitario <> preco_vigente(tipo_servico_id, trator_id, data)));
select pg_temp.confere('alertas de horímetro = serviços sinalizados na origem',
  not exists ((select id from v_alertas_horimetro except select id from servicos where motivo_revisao like '%Horímetro%')
    union all (select id from servicos where motivo_revisao like '%Horímetro%' except select id from v_alertas_horimetro)));
select pg_temp.confere('saldo dos devedores = saldo dos serviços realizados',
  (select sum(saldo) from v_devedores) = (select sum(saldo) from v_servicos where status = 'realizado' and saldo > 0.009));
select pg_temp.confere('faixas de atraso somam o saldo',
  not exists (select 1 from v_devedores where saldo <> coalesce(ate_30,0) + coalesce(de_31_60,0) + coalesce(de_61_90,0) + coalesce(mais_90,0)));
select pg_temp.confere('resumo mensal fecha com pagamentos e despesas',
  (select sum(recebido) - sum(despesas) from v_resumo_mensal)
  = (select sum(valor) from pagamentos where excluido_em is null) - (select sum(valor) from despesas where excluido_em is null));

-- ============ PERMISSÕES ============
set local role anon;
select pg_temp.confere('visitante sem login não lê clientes', pg_temp.barrado('select 1 from public.clientes'));
select pg_temp.confere('visitante sem login não lê views', pg_temp.barrado('select 1 from public.v_devedores'));

set local role authenticated;
select pg_temp.entrar(4);
select pg_temp.confere('conta não liberada não vê clientes nem views',
  (select count(*) from public.clientes) = 0 and (select count(*) from public.v_servicos) = 0);
select pg_temp.confere('conta não liberada só vê o próprio perfil', (select count(*) from public.perfis) = 1);
select pg_temp.confere('conta não liberada não consegue se liberar',
  pg_temp.linhas('update public.perfis set ativo = true, papel = ''admin''') = 0);

select pg_temp.entrar(3);
select pg_temp.confere('operador lê clientes', (select count(*) from public.clientes) > 0);
select pg_temp.confere('operador lança serviço', pg_temp.linhas('insert into public.servicos (cliente_id, valor_total) values (1, 100)') = 1);
select pg_temp.confere('operador não altera serviço', pg_temp.linhas('update public.servicos set valor_total = 0') = 0);
select pg_temp.confere('operador não lança pagamento',
  pg_temp.barrado('insert into public.pagamentos (cliente_id, servico_id, data, valor) values (1, 1, current_date, 1)'));
select pg_temp.confere('operador não lê a auditoria', (select count(*) from public.auditoria) = 0);
select pg_temp.confere('operador não muda o próprio papel', pg_temp.linhas('update public.perfis set papel = ''admin''') = 0);

select pg_temp.entrar(2);
select pg_temp.confere('tesouraria altera serviço', pg_temp.linhas('update public.servicos set observacoes = ''x'' where id = 1') = 1);
select pg_temp.confere('tesouraria não apaga de vez', pg_temp.linhas('delete from public.dependentes') = 0);
select pg_temp.confere('tesouraria não muda configuração', pg_temp.linhas('update public.configuracoes set valor = ''0''') = 0);
select pg_temp.confere('gerar mensalidades não duplica',
  public.gerar_mensalidades('2027-01-01') > 0 and public.gerar_mensalidades('2027-01-15') = 0);

create temp table antes on commit drop as
  select s.cliente_a, s.cliente_b, (select count(*) from public.servicos where cliente_id in (s.cliente_a, s.cliente_b)) as servicos
  from public.sugestoes_unificacao s where id = 1;
select public.mesclar_clientes(cliente_a, cliente_b) from antes;
select pg_temp.confere('unificar cadastros move os serviços e esconde o duplicado',
  (select (select count(*) from public.servicos where cliente_id = cliente_b) = servicos
      and not exists (select 1 from public.v_clientes where id = cliente_a) from antes));

-- ============ AUDITORIA ============
select set_config('app.importando', '1', true);
update public.servicos set observacoes = 'tentativa de escapar da auditoria' where id = 2;
select pg_temp.entrar(1);
select pg_temp.confere('usuário logado não desliga a auditoria',
  exists (select 1 from public.auditoria where tabela = 'servicos' and registro_id = '2'
          and depois->>'observacoes' like 'tentativa%' and usuario_email = 'tesouraria@example.com'));
select pg_temp.confere('auditoria guarda antes e depois',
  exists (select 1 from public.auditoria where tabela = 'configuracoes' and antes->>'valor' = '35.00' and depois->>'valor' = '38.00'));
select pg_temp.confere('auditoria distingue exclusão e restauração',
  (select count(distinct acao) from public.auditoria where tabela = 'pagamentos' and acao in ('EXCLUSAO','RESTAURACAO')) = 2);
select pg_temp.confere('nem o admin altera ou apaga a auditoria',
  pg_temp.barrado('update public.auditoria set acao = ''x''') and pg_temp.barrado('delete from public.auditoria'));

rollback;
