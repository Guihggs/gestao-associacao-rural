-- Funções chamadas pelo sistema. Todas rodam com as permissões de quem chama.

-- Preço vigente
create function public.preco_vigente(p_tipo bigint, p_trator bigint, p_data date default current_date)
returns numeric language sql stable set search_path = public as $$
  select valor from public.precos
  where tipo_servico_id = p_tipo and (trator_id = p_trator or trator_id is null) and vigente_desde <= coalesce(p_data, current_date)
  order by (trator_id is null), vigente_desde desc, id desc limit 1
$$;

-- Gera as mensalidades do mês para os associados ativos. Rodar de novo não duplica.
create function public.gerar_mensalidades(p_competencia date)
returns int language plpgsql security invoker set search_path = public as $$
declare v_valor numeric; v_dia int; n int;
begin
  if not public.pode_editar() then raise exception 'Sem permissão'; end if;
  select nullif(valor,'')::numeric into v_valor from public.configuracoes where chave='valor_mensalidade';
  select coalesce(nullif(valor,'')::int,10) into v_dia from public.configuracoes where chave='dia_vencimento';
  if v_valor is null or v_valor <= 0 then raise exception 'Configure o valor da mensalidade'; end if;
  insert into public.mensalidades (cliente_id, competencia, valor, vencimento)
  select id, date_trunc('month', p_competencia)::date, v_valor,
         (date_trunc('month', p_competencia) + make_interval(days => least(v_dia,28)-1))::date
  from public.clientes
  where associado and ativo and excluido_em is null and coalesce(situacao,'ATIVO') = 'ATIVO'
  on conflict (cliente_id, competencia) do nothing;
  get diagnostics n = row_count;
  return n;
end $$;

-- Une dois cadastros da mesma pessoa: move o histórico e completa no destino o que estiver vazio.
create function public.mesclar_clientes(p_origem bigint, p_destino bigint)
returns void language plpgsql security invoker set search_path = public as $$
declare o public.clientes;
begin
  if not public.pode_editar() then raise exception 'Sem permissão'; end if;
  if p_origem = p_destino then raise exception 'Escolha clientes diferentes'; end if;
  select * into o from public.clientes where id = p_origem and excluido_em is null;
  if not found then raise exception 'Cliente de origem não encontrado'; end if;
  if not exists (select 1 from public.clientes where id = p_destino and excluido_em is null) then
    raise exception 'Cliente de destino não encontrado';
  end if;
  update public.servicos set cliente_id = p_destino where cliente_id = p_origem;
  update public.pagamentos set cliente_id = p_destino where cliente_id = p_origem;
  update public.dependentes set cliente_id = p_destino where cliente_id = p_origem;
  update public.mensalidades m set cliente_id = p_destino where cliente_id = p_origem
    and not exists (select 1 from public.mensalidades x where x.cliente_id = p_destino and x.competencia = m.competencia);
  update public.clientes set matricula = null, excluido_em = now(),
    observacoes = concat_ws(' | ', observacoes, 'Unificado com o cliente #' || p_destino)
  where id = p_origem;
  update public.clientes d set
    apelido = coalesce(d.apelido, case when o.nome <> d.nome then o.nome end, o.apelido),
    telefone = coalesce(d.telefone, o.telefone), associado = d.associado or o.associado,
    matricula = coalesce(d.matricula, o.matricula), filiado_em = coalesce(d.filiado_em, o.filiado_em),
    nascimento = coalesce(d.nascimento, o.nascimento), situacao = coalesce(d.situacao, o.situacao),
    propriedade = coalesce(d.propriedade, o.propriedade), area_ha = coalesce(d.area_ha, o.area_ha),
    municipio = coalesce(d.municipio, o.municipio)
  where d.id = p_destino;
  update public.sugestoes_unificacao set descartada = true where p_origem in (cliente_a, cliente_b);
end $$;

-- Saldo de cada conta numa data (para o painel seguir o ano selecionado)
create function public.saldo_contas_em(p_data date)
returns table (conta text, saldo numeric, data_inicial date)
language sql stable security invoker set search_path = public as $$
  with ini as (
    select coalesce(nullif((select valor from configuracoes where chave='data_saldo_inicial'),'')::date, '1900-01-01') as data,
           coalesce(nullif((select valor from configuracoes where chave='saldo_inicial_banco'),'')::numeric, 0) as banco,
           coalesce(nullif((select valor from configuracoes where chave='saldo_inicial_caixa'),'')::numeric, 0) as caixa
  )
  select k.conta,
    (case when k.conta='banco' then ini.banco else ini.caixa end
     + coalesce(sum(case when l.tipo='entrada' then l.valor else -l.valor end)
                filter (where l.data >= ini.data and l.data <= p_data), 0))::numeric(12,2),
    ini.data
  from (values ('banco'),('caixa')) k(conta)
  cross join ini
  left join v_livro_caixa l on l.conta = k.conta
  group by k.conta, ini.banco, ini.caixa, ini.data
$$;
