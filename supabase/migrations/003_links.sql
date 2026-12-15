-- Private links per person: a calendar feed the iPhone Calendar app can subscribe to,
-- and a key the iPhone Shortcuts automation uses to send bank texts in.
create table public.user_links (
  user_id uuid primary key references auth.users(id) on delete cascade,
  feed_token text not null unique default encode(gen_random_bytes(18), 'hex'),
  ingest_token text not null unique default encode(gen_random_bytes(18), 'hex'),
  created_at timestamptz not null default now()
);
alter table public.user_links enable row level security;
create policy "own links" on public.user_links for select to authenticated
  using (user_id = auth.uid());

create or replace function public.my_links()
returns public.user_links language plpgsql security definer set search_path = public as $$
declare r user_links;
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  insert into user_links (user_id) values (auth.uid()) on conflict (user_id) do nothing;
  select * into r from user_links where user_id = auth.uid();
  return r;
end $$;

create or replace function public.reset_my_links()
returns public.user_links language plpgsql security definer set search_path = public as $$
declare r user_links;
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  update user_links set feed_token = encode(gen_random_bytes(18), 'hex'),
    ingest_token = encode(gen_random_bytes(18), 'hex') where user_id = auth.uid();
  return public.my_links();
end $$;

-- Calendars shared in by link (iCloud public calendar link, Google secret iCal address...).
create table public.calendar_subscriptions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  name text not null default 'Calendar',
  url text not null,
  last_synced_at timestamptz,
  last_error text,
  created_at timestamptz not null default now()
);
alter table public.calendar_subscriptions enable row level security;
create policy "own subscriptions" on public.calendar_subscriptions for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

revoke execute on function public.my_links(), public.reset_my_links() from public, anon;
grant execute on function public.my_links(), public.reset_my_links() to authenticated;
