-- OWNER REVIEW ONLY. Run separately after migrations 100-108.
-- PostgreSQL pg_cron is not available in PGlite; this file is not auto-executed.
begin;
create extension if not exists pg_cron;
-- Replace only this application's named job; leave unrelated jobs untouched.
do $$declare j record;begin
 for j in select jobid from cron.job where jobname='hms-critical-escalation' loop perform cron.unschedule(j.jobid);end loop;
end;$$;
select cron.schedule('hms-critical-escalation','* * * * *','select common.escalate_critical_results();');
commit;
-- Read-only verification:
select jobid,jobname,schedule,command,active from cron.job where jobname='hms-critical-escalation';
select d.jobid,d.status,d.return_message,d.start_time,d.end_time
from cron.job_run_details d join cron.job j on j.jobid=d.jobid
where j.jobname='hms-critical-escalation' order by d.start_time desc limit 20;
-- Rollback (owner action): select cron.unschedule(jobid) from cron.job where jobname='hms-critical-escalation';
-- Threshold is 15 minutes inside common.escalate_critical_results(), independent of the 1-minute schedule.
