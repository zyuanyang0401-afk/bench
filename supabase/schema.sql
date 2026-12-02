-- =====================================================================
-- BENCH 球隊管理：Supabase 資料庫設定
-- 用法：Supabase 後台 → SQL Editor → New query → 整份貼上 → Run
-- 可以重複執行（已存在的東西會略過或覆蓋成最新版）
-- =====================================================================

-- ---------- 資料表 ----------
create table if not exists public.profiles (
  id uuid primary key references auth.users on delete cascade,
  name text not null default '',
  avatar text not null default ''
);

create table if not exists public.teams (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  sport text not null default 'basketball',
  code text not null unique,
  logo text not null default '',
  practice_places jsonb,
  created_by uuid references auth.users on delete set null,
  created_at timestamptz not null default now()
);

create table if not exists public.team_members (
  team_id uuid not null references public.teams on delete cascade,
  user_id uuid not null references auth.users on delete cascade,
  role text not null default 'player' check (role in ('coach','player')),
  status text not null default 'pending' check (status in ('active','pending')),
  joined_at timestamptz not null default now(),
  primary key (team_id, user_id)
);
create index if not exists team_members_user_idx on public.team_members(user_id);

-- 球員、行程、戰術、筆記、提醒、出缺席都存在這張表，用 col 區分
create table if not exists public.docs (
  team_id uuid not null references public.teams on delete cascade,
  col text not null check (col in ('players','events','plays','notes','reminders','rsvps','links','games')),
  id text not null,
  data jsonb not null default '{}'::jsonb,
  owner uuid references auth.users on delete set null,
  updated_at timestamptz not null default now(),
  primary key (team_id, col, id)
);

-- ---------- 權限判斷用的函式 ----------
create or replace function public.is_member(t uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from team_members
                 where team_id = t and user_id = auth.uid() and status = 'active');
$$;

create or replace function public.is_coach(t uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from team_members
                 where team_id = t and user_id = auth.uid() and status = 'active' and role = 'coach');
$$;

-- ---------- 自動欄位 ----------
create or replace function public.docs_stamp() returns trigger
language plpgsql as $$
begin
  if tg_op = 'INSERT' then
    new.owner := coalesce(auth.uid(), new.owner);
  else
    new.owner := old.owner;           -- 建立者不能被改掉
    new.team_id := old.team_id;
    new.col := old.col;
  end if;
  new.updated_at := now();
  return new;
end $$;
drop trigger if exists docs_stamp on public.docs;
create trigger docs_stamp before insert or update on public.docs
  for each row execute function public.docs_stamp();

-- 新使用者第一次用 Google 登入時，自動建立個人資料（名字、頭像）
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into profiles (id, name, avatar)
  values (new.id,
          coalesce(new.raw_user_meta_data->>'full_name', new.raw_user_meta_data->>'name',
                   split_part(coalesce(new.email,''),'@',1), ''),
          coalesce(new.raw_user_meta_data->>'avatar_url', ''))
  on conflict (id) do nothing;
  return new;
end $$;
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

-- 補上已經登入過的人
insert into public.profiles (id, name, avatar)
select id,
       coalesce(raw_user_meta_data->>'full_name', raw_user_meta_data->>'name', split_part(coalesce(email,''),'@',1), ''),
       coalesce(raw_user_meta_data->>'avatar_url', '')
from auth.users
on conflict (id) do nothing;

-- ---------- 建隊、加入（只能透過這些函式新增成員） ----------
create or replace function public.create_team(p_name text, p_sport text) returns uuid
language plpgsql security definer set search_path = public as $$
declare t uuid; c text; tries int := 0;
begin
  if auth.uid() is null then raise exception 'not_signed_in'; end if;
  if coalesce(trim(p_name),'') = '' then raise exception 'name_required'; end if;
  loop
    c := '';
    for i in 1..6 loop
      c := c || substr('ABCDEFGHJKMNPQRSTUVWXYZ23456789', 1 + floor(random() * 31)::int, 1);
    end loop;
    exit when not exists (select 1 from teams where code = c);
    tries := tries + 1; if tries > 20 then raise exception 'code_failed'; end if;
  end loop;
  insert into teams (name, sport, code, created_by)
  values (trim(p_name), coalesce(nullif(p_sport,''),'basketball'), c, auth.uid())
  returning id into t;
  insert into team_members (team_id, user_id, role, status) values (t, auth.uid(), 'coach', 'active');
  return t;
end $$;

create or replace function public.join_team(p_code text) returns json
language plpgsql security definer set search_path = public as $$
declare t teams%rowtype; st text;
begin
  if auth.uid() is null then raise exception 'not_signed_in'; end if;
  select * into t from teams where code = upper(trim(p_code));
  if not found then raise exception 'code_not_found'; end if;
  insert into team_members (team_id, user_id, role, status)
  values (t.id, auth.uid(), 'player', 'pending')
  on conflict (team_id, user_id) do nothing;
  select status into st from team_members where team_id = t.id and user_id = auth.uid();
  return json_build_object('id', t.id, 'name', t.name, 'status', st);
end $$;

create or replace function public.my_pending() returns table (team_id uuid, name text)
language sql stable security definer set search_path = public as $$
  select t.id, t.name from team_members m join teams t on t.id = m.team_id
  where m.user_id = auth.uid() and m.status = 'pending';
$$;

grant execute on function public.create_team(text,text), public.join_team(text), public.my_pending(),
  public.is_member(uuid), public.is_coach(uuid) to authenticated;

-- 讓登入的使用者可以透過網站存取這些表（實際能看/改什麼由下面的 RLS 規則決定）
grant usage on schema public to authenticated;
grant select, insert, update, delete on public.profiles, public.teams, public.team_members, public.docs to authenticated;

-- ---------- 資料列權限（RLS） ----------
alter table public.profiles enable row level security;
alter table public.teams enable row level security;
alter table public.team_members enable row level security;
alter table public.docs enable row level security;

-- 個人資料：自己，以及同隊（含申請中）的人看得到
drop policy if exists profiles_select on public.profiles;
create policy profiles_select on public.profiles for select to authenticated using (
  id = auth.uid() or exists (
    select 1 from team_members a join team_members b on a.team_id = b.team_id
    where a.user_id = auth.uid() and a.status = 'active' and b.user_id = profiles.id));
drop policy if exists profiles_update on public.profiles;
create policy profiles_update on public.profiles for update to authenticated
  using (id = auth.uid()) with check (id = auth.uid());

-- 球隊：隊員看得到，教練可以改、可以刪
drop policy if exists teams_select on public.teams;
create policy teams_select on public.teams for select to authenticated using (is_member(id));
drop policy if exists teams_update on public.teams;
create policy teams_update on public.teams for update to authenticated using (is_coach(id)) with check (is_coach(id));
drop policy if exists teams_delete on public.teams;
create policy teams_delete on public.teams for delete to authenticated using (is_coach(id));

-- 成員：隊員看得到名單；教練可以核准、改角色、移除；每個人可以自己離開
drop policy if exists members_select on public.team_members;
create policy members_select on public.team_members for select to authenticated
  using (user_id = auth.uid() or is_member(team_id));
drop policy if exists members_update on public.team_members;
create policy members_update on public.team_members for update to authenticated
  using (is_coach(team_id)) with check (is_coach(team_id));
drop policy if exists members_delete on public.team_members;
create policy members_delete on public.team_members for delete to authenticated
  using (user_id = auth.uid() or is_coach(team_id));

-- 球隊資料：隊員都看得到
--   名單、行程、戰術、提醒、比賽紀錄：只有教練能改
--   筆記：隊員都能寫，自己的或教練能改刪
--   出缺席：每個人只能改自己的那一筆
--   帳號對應球員（links）：每個人只能設定自己的；教練可以幫任何人設定
drop policy if exists docs_select on public.docs;
create policy docs_select on public.docs for select to authenticated using (is_member(team_id));

drop policy if exists docs_insert on public.docs;
create policy docs_insert on public.docs for insert to authenticated with check (
  is_member(team_id) and (
    (col in ('players','events','plays','reminders','notes','links','games') and is_coach(team_id))
    or col = 'notes'
    or (col = 'rsvps' and id like '%:' || auth.uid()::text and data->>'user' = auth.uid()::text)
    or (col = 'links' and id = auth.uid()::text and data->>'user' = auth.uid()::text)));

drop policy if exists docs_update on public.docs;
create policy docs_update on public.docs for update to authenticated using (
  (is_coach(team_id) and col in ('players','events','plays','reminders','notes','links','games'))
  or (is_member(team_id) and col in ('notes','rsvps') and owner = auth.uid())
  or (is_member(team_id) and col = 'links' and id = auth.uid()::text)
) with check (
  (is_coach(team_id) and col in ('players','events','plays','reminders','notes','links','games'))
  or (is_member(team_id) and col = 'notes' and owner = auth.uid())
  or (is_member(team_id) and col = 'rsvps' and owner = auth.uid() and data->>'user' = auth.uid()::text)
  or (is_member(team_id) and col = 'links' and id = auth.uid()::text and data->>'user' = auth.uid()::text));

drop policy if exists docs_delete on public.docs;
create policy docs_delete on public.docs for delete to authenticated using (
  is_coach(team_id) or (is_member(team_id) and col in ('notes','rsvps') and owner = auth.uid())
  or (is_member(team_id) and col = 'links' and id = auth.uid()::text));

-- ---------- 照片與隊徽（私人儲存空間，只有隊員看得到） ----------
insert into storage.buckets (id, name, public) values ('media', 'media', false)
on conflict (id) do update set public = false;

drop policy if exists media_select on storage.objects;
create policy media_select on storage.objects for select to authenticated using (
  bucket_id = 'media' and (storage.foldername(name))[1] in (
    select team_id::text from public.team_members where user_id = auth.uid() and status = 'active'));
drop policy if exists media_insert on storage.objects;
create policy media_insert on storage.objects for insert to authenticated with check (
  bucket_id = 'media' and (storage.foldername(name))[1] in (
    select team_id::text from public.team_members where user_id = auth.uid() and status = 'active' and role = 'coach'));
drop policy if exists media_delete on storage.objects;
create policy media_delete on storage.objects for delete to authenticated using (
  bucket_id = 'media' and (storage.foldername(name))[1] in (
    select team_id::text from public.team_members where user_id = auth.uid() and status = 'active' and role = 'coach'));

-- ---------- 即時同步 ----------
do $$ begin
  begin alter publication supabase_realtime add table public.docs; exception when duplicate_object then null; end;
  begin alter publication supabase_realtime add table public.teams; exception when duplicate_object then null; end;
  begin alter publication supabase_realtime add table public.team_members; exception when duplicate_object then null; end;
end $$;


-- ===== 以下同 upgrade_photos_captain.sql（照片、隊長） =====
-- ---------- 1. 隊長 ----------
alter table public.team_members drop constraint if exists team_members_role_check;
alter table public.team_members add constraint team_members_role_check
  check (role in ('coach','captain','player'));

-- 可管理網站：教練或隊長
create or replace function public.is_coach(t uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from team_members
                 where team_id = t and user_id = auth.uid() and status = 'active' and role in ('coach','captain'));
$$;

-- 只有教練：改權限、刪球隊
create or replace function public.is_head(t uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from team_members
                 where team_id = t and user_id = auth.uid() and status = 'active' and role = 'coach');
$$;
grant execute on function public.is_head(uuid) to authenticated;

-- 隊長可以同意申請，但改角色只有教練能做（在 SQL Editor 手動改不受限制）
create or replace function public.members_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  new.team_id := old.team_id;
  new.user_id := old.user_id;
  if new.role is distinct from old.role and auth.uid() is not null and not is_head(old.team_id) then
    raise exception 'only_coach_can_change_role' using errcode = '42501';
  end if;
  return new;
end $$;
drop trigger if exists members_guard on public.team_members;
create trigger members_guard before update on public.team_members
  for each row execute function public.members_guard();

drop policy if exists members_delete on public.team_members;
create policy members_delete on public.team_members for delete to authenticated
  using (user_id = auth.uid() or is_head(team_id) or (is_coach(team_id) and role = 'player'));

drop policy if exists teams_delete on public.teams;
create policy teams_delete on public.teams for delete to authenticated using (is_head(id));

-- ---------- 2. 比賽照片 ----------
alter table public.docs drop constraint if exists docs_col_check;
alter table public.docs add constraint docs_col_check
  check (col in ('players','events','plays','notes','reminders','rsvps','links','games','photos'));

drop policy if exists docs_insert on public.docs;
create policy docs_insert on public.docs for insert to authenticated with check (
  is_member(team_id) and (
    (col in ('players','events','plays','reminders','notes','links','games') and is_coach(team_id))
    or col = 'notes'
    or (col = 'photos' and data->>'by' = auth.uid()::text)
    or (col = 'rsvps' and id like '%:' || auth.uid()::text and data->>'user' = auth.uid()::text)
    or (col = 'links' and id = auth.uid()::text and data->>'user' = auth.uid()::text)));

drop policy if exists docs_update on public.docs;
create policy docs_update on public.docs for update to authenticated using (
  (is_coach(team_id) and col in ('players','events','plays','reminders','notes','links','games','photos'))
  or (is_member(team_id) and col in ('notes','rsvps','photos') and owner = auth.uid())
  or (is_member(team_id) and col = 'links' and id = auth.uid()::text)
) with check (
  (is_coach(team_id) and col in ('players','events','plays','reminders','notes','links','games','photos'))
  or (is_member(team_id) and col in ('notes','photos') and owner = auth.uid())
  or (is_member(team_id) and col = 'rsvps' and owner = auth.uid() and data->>'user' = auth.uid()::text)
  or (is_member(team_id) and col = 'links' and id = auth.uid()::text and data->>'user' = auth.uid()::text));

drop policy if exists docs_delete on public.docs;
create policy docs_delete on public.docs for delete to authenticated using (
  is_coach(team_id) or (is_member(team_id) and col in ('notes','rsvps','photos') and owner = auth.uid())
  or (is_member(team_id) and col = 'links' and id = auth.uid()::text));

-- 儲存空間：照片檔名都以 ph- 開頭，所有隊員都能上傳；其他檔案（大頭貼、隊徽）只有教練／隊長
drop policy if exists media_insert on storage.objects;
create policy media_insert on storage.objects for insert to authenticated with check (
  bucket_id = 'media' and (
    (storage.foldername(name))[1] in (
      select team_id::text from public.team_members where user_id = auth.uid() and status = 'active' and role in ('coach','captain'))
    or ((storage.foldername(name))[1] in (
      select team_id::text from public.team_members where user_id = auth.uid() and status = 'active')
      and split_part(name, '/', 2) like 'ph-%')));

drop policy if exists media_delete on storage.objects;
create policy media_delete on storage.objects for delete to authenticated using (
  bucket_id = 'media' and (
    (storage.foldername(name))[1] in (
      select team_id::text from public.team_members where user_id = auth.uid() and status = 'active' and role in ('coach','captain'))
    or ((storage.foldername(name))[1] in (
      select team_id::text from public.team_members where user_id = auth.uid() and status = 'active')
      and split_part(name, '/', 2) like 'ph-%'
      and (owner = auth.uid() or owner_id = auth.uid()::text))));


-- ===== 以下同 upgrade_self_edit.sql（球員自己編輯資料） =====
-- 我對應到名單上的哪一位（同一位被兩個帳號對應時，兩個都不算）
create or replace function public.my_player(t uuid) returns text
language sql stable security definer set search_path = public as $$
  select l.data->>'player' from docs l
  where l.team_id = t and l.col = 'links' and l.id = auth.uid()::text
    and coalesce(l.data->>'player','') <> ''
    and is_member(t)
    and (select count(*) from docs o where o.team_id = t and o.col = 'links'
           and o.data->>'player' = l.data->>'player') = 1;
$$;
grant execute on function public.my_player(uuid) to authenticated;

-- 不是教練／隊長的人改名單時，只能動這幾個欄位
create or replace function public.players_self_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare ok text[] := array['photo','ht','wt','bd','pos','tel'];
begin
  if new.col = 'players' and auth.uid() is not null and not is_coach(old.team_id) then
    if (new.data - ok) is distinct from (old.data - ok) then
      raise exception 'players_can_only_edit_own_profile_fields' using errcode = '42501';
    end if;
  end if;
  return new;
end $$;
drop trigger if exists players_self_guard on public.docs;
create trigger players_self_guard before update on public.docs
  for each row execute function public.players_self_guard();

drop policy if exists docs_update on public.docs;
create policy docs_update on public.docs for update to authenticated using (
  (is_coach(team_id) and col in ('players','events','plays','reminders','notes','links','games','photos'))
  or (is_member(team_id) and col in ('notes','rsvps','photos') and owner = auth.uid())
  or (is_member(team_id) and col = 'links' and id = auth.uid()::text)
  or (col = 'players' and id = my_player(team_id))
) with check (
  (is_coach(team_id) and col in ('players','events','plays','reminders','notes','links','games','photos'))
  or (is_member(team_id) and col in ('notes','photos') and owner = auth.uid())
  or (is_member(team_id) and col = 'rsvps' and owner = auth.uid() and data->>'user' = auth.uid()::text)
  or (is_member(team_id) and col = 'links' and id = auth.uid()::text and data->>'user' = auth.uid()::text)
  or (col = 'players' and id = my_player(team_id)));

-- 儲存空間：隊員可以上傳自己的大頭貼（檔名 av- 開頭）和比賽照片（ph- 開頭）
drop policy if exists media_insert on storage.objects;
create policy media_insert on storage.objects for insert to authenticated with check (
  bucket_id = 'media' and (
    (storage.foldername(name))[1] in (
      select team_id::text from public.team_members where user_id = auth.uid() and status = 'active' and role in ('coach','captain'))
    or ((storage.foldername(name))[1] in (
      select team_id::text from public.team_members where user_id = auth.uid() and status = 'active')
      and (split_part(name, '/', 2) like 'ph-%' or split_part(name, '/', 2) like 'av-%'))));

drop policy if exists media_delete on storage.objects;
create policy media_delete on storage.objects for delete to authenticated using (
  bucket_id = 'media' and (
    (storage.foldername(name))[1] in (
      select team_id::text from public.team_members where user_id = auth.uid() and status = 'active' and role in ('coach','captain'))
    or ((storage.foldername(name))[1] in (
      select team_id::text from public.team_members where user_id = auth.uid() and status = 'active')
      and (split_part(name, '/', 2) like 'ph-%' or split_part(name, '/', 2) like 'av-%')
      and (owner = auth.uid() or owner_id = auth.uid()::text))));


-- ===== 以下同 upgrade_hide_code.sql（邀請碼只給教練／隊長） =====
-- 隊員可以讀球隊的這些欄位，但不包含 code（邀請碼）
revoke select on public.teams from authenticated;
grant select (id, name, sport, logo, practice_places, created_by, created_at) on public.teams to authenticated;

-- 教練／隊長取得邀請碼
create or replace function public.team_code(t uuid) returns text
language sql stable security definer set search_path = public as $$
  select code from teams where id = t and is_coach(t);
$$;
revoke all on function public.team_code(uuid) from public, anon;
grant execute on function public.team_code(uuid) to authenticated;

-- 球隊資料的即時同步會把整列（含邀請碼）送給所有隊員，所以把 teams 移出即時同步
-- （改隊名、隊徽後，其他人重新整理頁面就會看到）
do $$ begin
  alter publication supabase_realtime drop table public.teams;
exception when undefined_object or undefined_table then null; end $$;
