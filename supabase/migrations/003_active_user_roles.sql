-- Deny role-based access to inactive user accounts.
create or replace function public.get_my_role()
returns public.user_role
language sql
security definer
stable
set search_path = public
as $$
    select role from public.users where id = auth.uid() and is_active = true;
$$;
