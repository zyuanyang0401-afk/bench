-- =====================================================================
-- 升級：「比賽照片」分頁 ＋「隊長」權限
--   1. 隊長：跟教練一樣可以管理網站（名單、行程、戰術、比賽紀錄、提醒、同意申請）
--            但不能改任何人的權限、不能移除教練、不能刪除球隊（這些只有教練能做）
--   2. 比賽照片：所有隊員都能上傳、下載；自己上傳的照片自己能刪，教練／隊長能刪全部
-- 用法：Supabase → SQL Editor → New query → 整份貼上 → Run（重複執行沒關係）
-- =====================================================================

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
