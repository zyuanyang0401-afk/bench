-- =====================================================================
-- 升級：邀請碼只有教練和隊長看得到
--   球員就算自己去查資料庫，也讀不到邀請碼這個欄位
--   教練／隊長透過 team_code() 取得邀請碼
-- 用法：Supabase → SQL Editor → New query → 整份貼上 → Run（重複執行沒關係）
-- =====================================================================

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
