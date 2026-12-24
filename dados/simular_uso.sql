-- Um dia de uso, para a auditoria ter o que mostrar. Cada bloco entra como uma conta,
-- passando pelas mesmas permissões que o sistema.

-- O operador lança um serviço
begin;
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-4000-8000-000000000003', true);
insert into public.servicos (data, trator_id, implemento_id, operador_id, cliente_id, tipo_servico_id, horimetro_inicial, horimetro_final, horas, valor_unitario, valor_total)
select '2026-12-20', 1, 2, 1, 5, 2, h, h + 3, 3, p, p * 3
from (select horimetro_atual h, public.preco_vigente(2, 1, '2026-12-20') p from public.v_manutencao_tratores where id = 1) x;
commit;

-- A tesouraria dá desconto nele, recebe, exclui o recebimento por engano
begin;
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-4000-8000-000000000002', true);
update public.servicos set desconto = 20, desconto_motivo = 'Pagamento à vista' where id = (select max(id) from public.servicos);
insert into public.pagamentos (cliente_id, servico_id, data, valor, forma, conta, recebedor)
select cliente_id, id, '2026-12-20', valor_total - desconto, 'pix', 'banco', 'Tesouraria' from public.servicos order by id desc limit 1;
update public.pagamentos set excluido_em = now() where id = (select max(id) from public.pagamentos);
commit;

-- O admin restaura o recebimento e reajusta a mensalidade
begin;
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-4000-8000-000000000001', true);
update public.pagamentos set excluido_em = null where id = (select max(id) from public.pagamentos);
update public.configuracoes set valor = '38.00' where chave = 'valor_mensalidade';
commit;
