-- Acesso por linha (RLS): vale para qualquer caminho até o banco, não só para a tela.

do $$
declare t text;
begin
  foreach t in array array['perfis','auditoria','configuracoes','clientes','dependentes','sugestoes_unificacao','tratores',
                           'implementos','operadores','tipos_servico','precos','servicos','mensalidades','pagamentos',
                           'despesas','manutencoes','caixa_lancamentos'] loop
    execute format('alter table public.%I enable row level security', t);
  end loop;

  -- Usuário ativo lê; admin e tesoureiro incluem e alteram; só admin apaga de vez
  foreach t in array array['clientes','dependentes','sugestoes_unificacao','tratores','implementos','operadores','tipos_servico',
                           'precos','servicos','mensalidades','pagamentos','despesas','manutencoes','caixa_lancamentos'] loop
    execute format('create policy ler on public.%I for select to authenticated using (public.eh_usuario())', t);
    execute format('create policy editar_ins on public.%I for insert to authenticated with check (public.pode_editar())', t);
    execute format('create policy editar_upd on public.%I for update to authenticated using (public.pode_editar()) with check (public.pode_editar())', t);
    execute format('create policy excluir on public.%I for delete to authenticated using (public.eh_admin())', t);
  end loop;
end $$;

-- O operador também lança serviços e cadastra clientes, mas não altera nem apaga
create policy operador_ins on public.servicos for insert to authenticated with check (public.meu_papel() = 'operador');
create policy operador_ins on public.clientes for insert to authenticated with check (public.meu_papel() = 'operador');

-- Configurações: todos leem, só admin muda
create policy ler on public.configuracoes for select to authenticated using (public.eh_usuario());
create policy admin_ins on public.configuracoes for insert to authenticated with check (public.eh_admin());
create policy admin_upd on public.configuracoes for update to authenticated using (public.eh_admin()) with check (public.eh_admin());
create policy admin_del on public.configuracoes for delete to authenticated using (public.eh_admin());

-- Perfis: cada um vê o seu, usuários ativos veem todos, só admin muda papel e libera conta
create policy ler on public.perfis for select to authenticated using (public.eh_usuario() or id = auth.uid());
create policy admin_upd on public.perfis for update to authenticated using (public.eh_admin()) with check (public.eh_admin());

-- Auditoria: só admin lê
create policy ler on public.auditoria for select to authenticated using (public.eh_admin());

-- ============ GRANTS ============
grant usage on schema public to authenticated;
grant select, insert, update, delete on all tables in schema public to authenticated;
grant usage, select on all sequences in schema public to authenticated;
-- Ninguém escreve na auditoria pela API, nem o admin: só o gatilho
revoke insert, update, delete on public.auditoria from authenticated;

revoke all on all tables in schema public from anon;
-- No Supabase, funções novas já nascem liberadas para anon e authenticated
revoke execute on all functions in schema public from public, anon, authenticated;
grant execute on function
  public.meu_papel(), public.pode_editar(), public.eh_admin(), public.eh_usuario(),
  public.preco_vigente(bigint, bigint, date), public.gerar_mensalidades(date),
  public.mesclar_clientes(bigint, bigint), public.saldo_contas_em(date)
to authenticated;
