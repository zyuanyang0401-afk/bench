-- =====================================================================
-- 升級：加入「帳號對應名單球員」功能
-- 用法：Supabase → SQL Editor → New query → 整份貼上 → Run（執行一次即可，重複執行也沒關係）
-- =====================================================================
alter table public.docs drop constraint if exists docs_col_check;
alter table public.docs add constraint docs_col_check
  check (col in ('players','events','plays','notes','reminders','rsvps','links'));

drop policy if exists docs_insert on public.docs;
create policy docs_insert on public.docs for insert to authenticated with check (
  is_member(team_id) and (
    (col in ('players','events','plays','reminders','notes','links') and is_coach(team_id))
    or col = 'notes'
    or (col = 'rsvps' and id like '%:' || auth.uid()::text and data->>'user' = auth.uid()::text)
    or (col = 'links' and id = auth.uid()::text and data->>'user' = auth.uid()::text)));

drop policy if exists docs_update on public.docs;
create policy docs_update on public.docs for update to authenticated using (
  (is_coach(team_id) and col in ('players','events','plays','reminders','notes','links'))
  or (is_member(team_id) and col in ('notes','rsvps') and owner = auth.uid())
  or (is_member(team_id) and col = 'links' and id = auth.uid()::text)
) with check (
  (is_coach(team_id) and col in ('players','events','plays','reminders','notes','links'))
  or (is_member(team_id) and col = 'notes' and owner = auth.uid())
  or (is_member(team_id) and col = 'rsvps' and owner = auth.uid() and data->>'user' = auth.uid()::text)
  or (is_member(team_id) and col = 'links' and id = auth.uid()::text and data->>'user' = auth.uid()::text));

drop policy if exists docs_delete on public.docs;
create policy docs_delete on public.docs for delete to authenticated using (
  is_coach(team_id) or (is_member(team_id) and col in ('notes','rsvps') and owner = auth.uid())
  or (is_member(team_id) and col = 'links' and id = auth.uid()::text));

