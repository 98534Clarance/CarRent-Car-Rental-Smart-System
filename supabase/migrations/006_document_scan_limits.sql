create table private.document_scan_usage (
  owner_id uuid not null references public.users(id) on delete cascade,
  usage_date date not null,
  scan_count integer not null default 0 check (scan_count between 0 and 50),
  updated_at timestamptz not null default now(),
  primary key (owner_id, usage_date)
);

alter table private.document_scan_usage enable row level security;
revoke all on private.document_scan_usage from public, anon, authenticated;

create or replace function public.consume_document_scan(p_owner_id uuid)
returns boolean
language plpgsql
security definer
set search_path = pg_catalog
as $$
declare
  scan_allowed boolean := false;
begin
  if coalesce(auth.role(), '') <> 'service_role' then
    raise insufficient_privilege using message = 'service role required';
  end if;

  insert into private.document_scan_usage as usage (
    owner_id,
    usage_date,
    scan_count
  )
  values (p_owner_id, timezone('UTC', now())::date, 1)
  on conflict (owner_id, usage_date)
  do update set
    scan_count = usage.scan_count + 1,
    updated_at = now()
  where usage.scan_count < 50
  returning true into scan_allowed;

  return coalesce(scan_allowed, false);
end;
$$;

revoke all on function public.consume_document_scan(uuid)
  from public, anon, authenticated;
grant execute on function public.consume_document_scan(uuid)
  to service_role;
