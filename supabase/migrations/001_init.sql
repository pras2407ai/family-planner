-- Family Planner schema: families, shared calendars, items with invitees,
-- groceries and expenses. All tables use row level security.

create extension if not exists pgcrypto;

-- ---------------------------------------------------------------- profiles
create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null default '',
  email text not null default '',
  color int not null default 0,
  created_at timestamptz not null default now()
);

create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, display_name, email)
  values (
    new.id,
    coalesce(nullif(new.raw_user_meta_data->>'display_name', ''), split_part(new.email, '@', 1)),
    lower(coalesce(new.email, ''))
  )
  on conflict (id) do nothing;
  return new;
end $$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- ---------------------------------------------------------------- families
create table public.families (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  invite_code text not null unique default upper(substr(md5(random()::text), 1, 6)),
  created_by uuid not null references auth.users(id),
  created_at timestamptz not null default now()
);

-- One family per person keeps "my family" unambiguous.
create table public.family_members (
  family_id uuid not null references public.families(id) on delete cascade,
  user_id uuid not null unique references auth.users(id) on delete cascade,
  role text not null default 'member' check (role in ('owner', 'member')),
  joined_at timestamptz not null default now(),
  primary key (family_id, user_id)
);

create table public.family_invites (
  id uuid primary key default gen_random_uuid(),
  family_id uuid not null references public.families(id) on delete cascade,
  email text not null,
  invited_by uuid not null references auth.users(id),
  status text not null default 'pending' check (status in ('pending', 'accepted', 'declined')),
  created_at timestamptz not null default now()
);
create index on public.family_invites (lower(email));

-- Helpers (security definer so policies don't recurse).
create or replace function public.my_family_id()
returns uuid language sql stable security definer set search_path = public as $$
  select family_id from public.family_members where user_id = auth.uid()
$$;

create or replace function public.family_peer_ids()
returns setof uuid language sql stable security definer set search_path = public as $$
  select auth.uid()
  union
  select m.user_id from public.family_members m
  where m.family_id = (select family_id from public.family_members where user_id = auth.uid())
$$;

create or replace function public.create_family(p_name text)
returns uuid language plpgsql security definer set search_path = public as $$
declare fid uuid;
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  if exists (select 1 from family_members where user_id = auth.uid()) then
    raise exception 'You are already in a family. Leave it first.';
  end if;
  insert into families (name, created_by) values (p_name, auth.uid()) returning id into fid;
  insert into family_members (family_id, user_id, role) values (fid, auth.uid(), 'owner');
  return fid;
end $$;

create or replace function public.join_family_by_code(p_code text)
returns uuid language plpgsql security definer set search_path = public as $$
declare fid uuid;
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  select id into fid from families where invite_code = upper(trim(p_code));
  if fid is null then raise exception 'No family has that code.'; end if;
  if exists (select 1 from family_members where user_id = auth.uid()) then
    raise exception 'You are already in a family. Leave it first.';
  end if;
  insert into family_members (family_id, user_id) values (fid, auth.uid());
  update family_invites set status = 'accepted'
    where family_id = fid and lower(email) = lower(auth.email()) and status = 'pending';
  return fid;
end $$;

create or replace function public.respond_family_invite(p_invite uuid, p_accept boolean)
returns void language plpgsql security definer set search_path = public as $$
declare inv family_invites;
begin
  select * into inv from family_invites
    where id = p_invite and lower(email) = lower(auth.email()) and status = 'pending';
  if inv.id is null then raise exception 'Invite not found.'; end if;
  if p_accept then
    if exists (select 1 from family_members where user_id = auth.uid()) then
      raise exception 'You are already in a family. Leave it first.';
    end if;
    insert into family_members (family_id, user_id) values (inv.family_id, auth.uid());
  end if;
  update family_invites set status = case when p_accept then 'accepted' else 'declined' end
    where id = p_invite;
end $$;

create or replace function public.leave_family()
returns void language sql security definer set search_path = public as $$
  delete from family_members where user_id = auth.uid();
$$;

-- ---------------------------------------------------------------- calendar
-- Events copied from each person's phone calendar so the family can see them.
create table public.calendar_events (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  source_id text not null,
  calendar_name text not null default '',
  title text not null default '',
  location text,
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  all_day boolean not null default false,
  synced_at timestamptz not null default now(),
  unique (user_id, source_id)
);
create index on public.calendar_events (user_id, starts_at);

-- ---------------------------------------------------------------- items
create table public.items (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  kind text not null check (kind in ('appointment', 'reminder', 'todo')),
  title text not null,
  notes text,
  location text,
  starts_at timestamptz,
  ends_at timestamptz,
  due_at timestamptz,
  all_day boolean not null default false,
  is_private boolean not null default false,
  status text not null default 'open' check (status in ('open', 'completed', 'closed')),
  completed_at timestamptz,
  completed_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index on public.items (owner_id, status);

create table public.item_invitees (
  item_id uuid not null references public.items(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  response text not null default 'pending'
    check (response in ('pending', 'accepted', 'declined', 'proposed')),
  proposed_start timestamptz,
  proposed_end timestamptz,
  note text,
  responded_at timestamptz,
  primary key (item_id, user_id)
);
create index on public.item_invitees (user_id);

create or replace function public.is_item_invitee(p_item uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from item_invitees where item_id = p_item and user_id = auth.uid())
$$;

create or replace function public.can_see_item(p_item uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from items i where i.id = p_item and (
      i.owner_id = auth.uid()
      or exists (select 1 from item_invitees v where v.item_id = i.id and v.user_id = auth.uid())
      or (not i.is_private and i.owner_id in (select public.family_peer_ids()))
    )
  )
$$;

create or replace function public.is_item_owner(p_item uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from items where id = p_item and owner_id = auth.uid())
$$;

-- ---------------------------------------------------------------- groceries
create table public.grocery_items (
  id uuid primary key default gen_random_uuid(),
  family_id uuid not null references public.families(id) on delete cascade,
  name text not null,
  quantity text,
  category text not null default 'Other',
  checked boolean not null default false,
  added_by uuid not null default auth.uid() references auth.users(id),
  checked_by uuid references auth.users(id),
  created_at timestamptz not null default now()
);
create index on public.grocery_items (family_id, checked);

-- ---------------------------------------------------------------- expenses
create table public.expenses (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  amount numeric(12, 2) not null check (amount >= 0),
  currency text not null default 'EUR',
  merchant text not null default '',
  category text not null default 'Other',
  occurred_at timestamptz not null default now(),
  source text not null default 'manual' check (source in ('manual', 'sms', 'notification')),
  source_hash text,
  raw_text text,
  is_shared boolean not null default true,
  created_at timestamptz not null default now(),
  unique (user_id, source_hash)
);
create index on public.expenses (user_id, occurred_at);

-- ---------------------------------------------------------------- RLS
alter table public.profiles enable row level security;
alter table public.families enable row level security;
alter table public.family_members enable row level security;
alter table public.family_invites enable row level security;
alter table public.calendar_events enable row level security;
alter table public.items enable row level security;
alter table public.item_invitees enable row level security;
alter table public.grocery_items enable row level security;
alter table public.expenses enable row level security;

create policy "see self and family" on public.profiles for select to authenticated
  using (id in (select public.family_peer_ids()));
create policy "update self" on public.profiles for update to authenticated
  using (id = auth.uid()) with check (id = auth.uid());

create policy "see my family" on public.families for select to authenticated
  using (id = public.my_family_id()
    or id in (select family_id from public.family_invites where lower(email) = lower(auth.email())));
create policy "rename my family" on public.families for update to authenticated
  using (id = public.my_family_id()) with check (id = public.my_family_id());

create policy "see members" on public.family_members for select to authenticated
  using (family_id = public.my_family_id());

create policy "see invites" on public.family_invites for select to authenticated
  using (family_id = public.my_family_id() or lower(email) = lower(auth.email()));
create policy "send invites" on public.family_invites for insert to authenticated
  with check (family_id = public.my_family_id() and invited_by = auth.uid());
create policy "cancel invites" on public.family_invites for delete to authenticated
  using (family_id = public.my_family_id());

create policy "see family calendars" on public.calendar_events for select to authenticated
  using (user_id in (select public.family_peer_ids()));
create policy "write own calendar" on public.calendar_events for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

create policy "see items" on public.items for select to authenticated
  using (owner_id = auth.uid() or public.is_item_invitee(id)
    or (not is_private and owner_id in (select public.family_peer_ids())));
create policy "create items" on public.items for insert to authenticated
  with check (owner_id = auth.uid());
create policy "update items" on public.items for update to authenticated
  using (owner_id = auth.uid() or public.is_item_invitee(id))
  with check (owner_id = auth.uid() or public.is_item_invitee(id));
create policy "delete items" on public.items for delete to authenticated
  using (owner_id = auth.uid());

create policy "see invitees" on public.item_invitees for select to authenticated
  using (public.can_see_item(item_id));
create policy "owner adds invitees" on public.item_invitees for insert to authenticated
  with check (public.is_item_owner(item_id) and user_id in (select public.family_peer_ids()));
create policy "owner removes invitees" on public.item_invitees for delete to authenticated
  using (public.is_item_owner(item_id));
create policy "respond or owner resets" on public.item_invitees for update to authenticated
  using (user_id = auth.uid() or public.is_item_owner(item_id))
  with check (user_id = auth.uid() or public.is_item_owner(item_id));

create policy "family groceries" on public.grocery_items for all to authenticated
  using (family_id = public.my_family_id()) with check (family_id = public.my_family_id());

create policy "see expenses" on public.expenses for select to authenticated
  using (user_id = auth.uid() or (is_shared and user_id in (select public.family_peer_ids())));
create policy "write own expenses" on public.expenses for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

-- ---------------------------------------------------------------- realtime
alter publication supabase_realtime add table
  public.items, public.item_invitees, public.grocery_items, public.family_invites;
