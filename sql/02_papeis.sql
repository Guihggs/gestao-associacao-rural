-- Quem é o usuário e o que ele pode. As políticas de acesso (06) usam estas funções.
-- São "security definer" para ler perfis sem cair na própria política de perfis.

create function public.meu_papel()
returns text language sql stable security definer set search_path = public as $$
  select papel from public.perfis where id = auth.uid() and ativo
$$;

create function public.pode_editar()
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.meu_papel() in ('admin','tesoureiro'), false)
$$;

create function public.eh_admin()
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.meu_papel() = 'admin', false)
$$;

create function public.eh_usuario()
returns boolean language sql stable security definer set search_path = public as $$
  select public.meu_papel() is not null
$$;

-- A primeira conta vira administrador. As seguintes entram como operador INATIVO:
-- não leem nada até um administrador liberar.
create function public.novo_usuario()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_primeiro boolean := not exists (select 1 from public.perfis);
begin
  insert into public.perfis (id, email, nome, papel, ativo)
  values (new.id, new.email, coalesce(new.raw_user_meta_data->>'nome', split_part(new.email, '@', 1)),
          case when v_primeiro then 'admin' else 'operador' end, v_primeiro);
  return new;
end $$;

create trigger on_auth_user_created after insert on auth.users
for each row execute function public.novo_usuario();
