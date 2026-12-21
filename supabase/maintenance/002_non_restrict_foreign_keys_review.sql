-- Read only. NO ACTION converts to RESTRICT in a later reviewed change.
-- CASCADE or SET NULL on clinical, billing or audit history is a defect.
-- Review SET DEFAULT and all other deviations individually before changing them.
select c.conrelid::regclass as child,c.conname,c.confrelid::regclass as parent,
 case c.confdeltype when 'a' then 'NO ACTION' when 'c' then 'CASCADE'
 when 'n' then 'SET NULL' when 'd' then 'SET DEFAULT' end as delete_action,
 pg_get_constraintdef(c.oid) as definition
from pg_constraint c join pg_namespace n on n.oid=c.connamespace
where c.contype='f' and c.confdeltype<>'r'
 and n.nspname in ('security','hospital','patient','clinical','laboratory','finance','common')
order by 1,2;
