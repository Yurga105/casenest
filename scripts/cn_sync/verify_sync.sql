-- Верификация результата cn_sync: клиенты/проекты/модули/артефакты/шаги/пункты.
-- Запуск (стенд Windows): docker cp scripts/cn_sync/verify_sync.sql casenest-db-1:/tmp/
--   docker exec casenest-db-1 psql -U postgres -d postgres -f /tmp/verify_sync.sql
\pset pager off
\echo === клиент CaseNest / проект TMS: модули и артефакты
select c.name as client, p.name as project,
       (select count(*) from modules m where m.project_id = p.id) as modules,
       (select count(*) from artifacts a join modules m on m.id = a.module_id
         where m.project_id = p.id) as artifacts
from clients c join projects p on p.client_id = c.id
where c.name = 'CaseNest';

\echo === артефакты по модулям и типам
select m.name as module, a.type, count(*) as cnt
from artifacts a
join modules m on m.id = a.module_id
join projects p on p.id = m.project_id
join clients c on c.id = p.client_id
where c.name = 'CaseNest'
group by 1, 2 order by 1, 2;

\echo === шаги тест-кейсов (всего / с ожидаемым результатом) и пункты чек-листов
select
  (select count(*) from steps s join artifacts a on a.id = s.artifact_id
     join modules m on m.id = a.module_id
     where m.project_id = (select id from projects where name = 'TMS')) as steps,
  (select count(*) from steps s join artifacts a on a.id = s.artifact_id
     join modules m on m.id = a.module_id
     where m.project_id = (select id from projects where name = 'TMS')
       and s.expected_result is not null) as steps_with_expected,
  (select count(*) from checklist_items ci join artifacts a on a.id = ci.artifact_id
     join modules m on m.id = a.module_id
     where m.project_id = (select id from projects where name = 'TMS')) as checklist_items;

\echo === приоритеты
select a.priority, count(*) from artifacts a
join modules m on m.id = a.module_id
join projects p on p.id = m.project_id
join clients c on c.id = p.client_id
where c.name = 'CaseNest' group by 1 order by 2 desc;

\echo === авторство артефактов
select coalesce(pr.full_name, '<без автора>') as author, count(a.id) as artifacts
from artifacts a left join profiles pr on pr.id = a.created_by
join modules m on m.id = a.module_id
join projects p on p.id = m.project_id
join clients c on c.id = p.client_id
where c.name = 'CaseNest' group by 1;

\echo === участники клиента CaseNest
select pr.full_name, cm.role
from client_members cm
join profiles pr on pr.id = cm.user_id
where cm.client_id = (select id from clients where name = 'CaseNest');
