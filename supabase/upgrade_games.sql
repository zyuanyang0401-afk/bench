-- =====================================================================
-- 升級：加入「比賽紀錄」分頁
-- 比賽紀錄（含每位球員的數據）只有教練能新增、修改；隊員都看得到
-- 用法：Supabase → SQL Editor → New query → 整份貼上 → Run（重複執行沒關係）
-- =====================================================================
alter table public.docs drop constraint if exists docs_col_check;
alter table public.docs add constraint docs_col_check
  check (col in ('players','events','plays','notes','reminders','rsvps','links','games'));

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

