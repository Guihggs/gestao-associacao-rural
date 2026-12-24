-- Contas fictícias. O gatilho cria o perfil de cada uma; aqui só ajustamos papel e liberação.
insert into auth.users (id, email, raw_user_meta_data) values ('00000000-0000-4000-8000-000000000001', 'admin@example.com', '{"nome":"Conta Admin"}');
insert into auth.users (id, email, raw_user_meta_data) values
  ('00000000-0000-4000-8000-000000000002', 'tesouraria@example.com', '{"nome":"Conta Tesouraria"}'),
  ('00000000-0000-4000-8000-000000000003', 'operador@example.com',   '{"nome":"Conta Operador"}'),
  ('00000000-0000-4000-8000-000000000004', 'pendente@example.com',   '{"nome":"Conta Pendente"}');
update public.perfis set papel = 'tesoureiro', ativo = true where email = 'tesouraria@example.com';
update public.perfis set ativo = true where email = 'operador@example.com';
