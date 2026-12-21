
-- Owner reviews and applies after 100-104. Tests use a minimal Storage catalog; live Storage API verification remains required.
begin;
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values('patient-documents','patient-documents',false,10485760,array['application/pdf','image/jpeg','image/png']) on conflict(id) do update set public=false,file_size_limit=excluded.file_size_limit,allowed_mime_types=excluded.allowed_mime_types;
create or replace function common.can_access_document_path(p_path text) returns boolean language plpgsql stable security definer set search_path='' as $$
 declare encounter_key uuid;begin
  begin encounter_key:=split_part(p_path,'/',1)::uuid;exception when invalid_text_representation then return false;end;
  return security.can_clinical(encounter_key);
 end;
$$;
revoke all on function common.can_access_document_path(text) from public,anon;
grant execute on function common.can_access_document_path(text) to authenticated;
create policy hms_document_upload on storage.objects for insert to authenticated with check(bucket_id='patient-documents' and common.can_access_document_path(name));
create policy hms_document_read on storage.objects for select to authenticated using(bucket_id='patient-documents' and common.can_access_document_path(name));
-- No app delete or overwrite permission: document history is preserved.
commit;
