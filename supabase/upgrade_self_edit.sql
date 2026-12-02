-- =====================================================================
-- 升級：球員（和職員）可以自己更新名單上的資料
--   能改：大頭貼、位置、身高、體重、生日（職員：大頭貼、生日、電話）
--   不能改：姓名、背號、狀態、隊長、身分，也改不到別人的資料
--   條件：帳號已經對應到名單上自己的名字（而且沒有別的帳號對應到同一個人）
-- 需要先執行過 upgrade_photos_captain.sql
-- 用法：Supabase → SQL Editor → New query → 整份貼上 → Run（重複執行沒關係）
-- =====================================================================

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
