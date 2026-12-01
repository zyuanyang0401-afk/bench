-- =====================================================================
-- 新增教練團與球隊經理（資料來自 115 學年度報名表）
-- 用法：Supabase → SQL Editor → New query → 整份貼上 → Run（重複執行不會重複新增）
-- =====================================================================
insert into public.docs (team_id, col, id, data)
select t.id, 'players', x.id, x.data::jsonb
from public.teams t,
     (values
       ('s-headcoach', '{"kind":"總教練","name":"張容軒","tel":"","num":"","pos":"","st":"ok","ht":"","wt":"","bd":"","photo":""}'),
       ('s-coach1',    '{"kind":"教練","name":"楊鎮遠","tel":"","num":"","pos":"","st":"ok","ht":"","wt":"","bd":"","photo":""}'),
       ('s-manager1',  '{"kind":"球隊經理","name":"賴子謙","tel":"","num":"","pos":"","st":"ok","ht":"","wt":"","bd":"","photo":""}')
     ) as x(id, data)
where t.name = '國立臺灣師範大學一般組男籃'
on conflict (team_id, col, id) do nothing;
