-- Forward-only validation for new writes. Do not rewrite historical data.
begin;
set local lock_timeout='5s';

create function security.validate_input(k text, v text) returns void
language plpgsql immutable strict set search_path='' as $$
declare
  lim integer := case
    when k in ('employee_code','room_number','bed_number') then 32
    when k in ('code','registration_number','component_code') then 64
    when k='barcode' then 128
    when k in ('full_name','emergency_contact_name') then 160
    when k in ('address','value','reference_range') then 1000
    when k in ('reason','message','reaction','definition_change_reason') then 4000
    when k='instructions' then 8000
    when k='content' then 32000
    else 200 end;
begin
  if v !~ '[^[:space:]]' then raise exception '% is required.',replace(k,'_',' '); end if;
  if length(v)>lim or
     (case when k in ('address','reason','message','reaction','instructions','content')
           then translate(v,E'\r\n\t','') else v end) ~ '[[:cntrl:]]' then
    raise exception 'Check % (maximum % characters).', replace(k,'_',' '),lim;
  end if;
  if k in ('phone','emergency_contact_phone') and v !~ '^\+923[0-9]{9}$' then
    raise exception 'Use a Pakistani mobile number.';
  elsif k='employee_code' and v !~ '^[A-Za-z0-9][A-Za-z0-9._/-]{0,31}$' then
    raise exception 'Invalid employee code.';
  elsif k in ('full_name','name','emergency_contact_name','specialization','designation','qualification')
        and v !~ '[[:alpha:]]' then
    raise exception 'Include a letter in %.',replace(k,'_',' ');
  elsif k in ('code','registration_number','room_number','bed_number','barcode')
        and v !~ '[[:alnum:]]' then
    raise exception 'Include a letter or digit in %.',replace(k,'_',' ');
  end if;
end;
$$;

-- Staff creation uses the Auth provisioning trigger, outside hms_command.
create function security.validate_staff_input() returns trigger
language plpgsql set search_path='' as $$
declare k text; row_data jsonb:=to_jsonb(new);
begin
  foreach k in array array['full_name','employee_code','phone','designation',
                            'specialization','qualification','registration_number'] loop
    if tg_op='INSERT' or (row_data->>k) is distinct from (to_jsonb(old)->>k) then
      perform security.validate_input(k,row_data->>k);
    end if;
  end loop;
  return new;
end;
$$;
create trigger profile_input before insert or update on security.profiles
  for each row execute function security.validate_staff_input();
create trigger doctor_input before insert or update on security.doctors
  for each row execute function security.validate_staff_input();

-- Keep all seven public RPC signatures and the existing transaction dispatcher.
alter function security.execute_command(text,text,jsonb) rename to execute_command_v3;
create function security.execute_command(p_schema text,p_action text,p_payload jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare k text; v jsonb; previous numeric; current_limit numeric; start_time timestamptz;
begin
  if not security.is_ready() then
    raise exception 'An active staff session and completed password change are required.' using errcode='42501';
  end if;
  if jsonb_typeof(p_payload) is distinct from 'object' then raise exception 'Expected a form.'; end if;
  for k,v in select * from jsonb_each(p_payload) loop
    if v='null'::jsonb then continue; end if;
    if k in ('full_name','emergency_contact_name','phone','emergency_contact_phone','employee_code',
        'specialization','qualification','registration_number','designation','name','code','category',
        'room_number','bed_number','address','message','reason','content','instructions','reaction',
        'definition_change_reason','barcode','specimen_type','unit','reference_range','component_code',
        'medication_name','dose','route','frequency','duration','expected_ward_type','reference',
        'allergen','severity','consciousness','value') then
      if jsonb_typeof(v)<>'string' and not (k='value' and jsonb_typeof(v)='number') then
        raise exception 'Invalid %.',replace(k,'_',' ');
      end if;
      perform security.validate_input(k,p_payload->>k);
    end if;
  end loop;
  if p_action in ('save_note','amend_note') and jsonb_typeof(p_payload->'diagnosis_data')='array' then
    if (select coalesce(sum(length(d->>'kind')+length(d->>'text')+3),0)
        from jsonb_array_elements(p_payload->'diagnosis_data') d)>32001 or
       exists (select from jsonb_array_elements(p_payload->'diagnosis_data') d
               where d->>'text' !~ '[^[:space:]]' or d->>'text' ~ '[[:cntrl:]]') then
      raise exception 'Check the diagnosis lines and keep the total within 32000 characters.';
    end if;
  elsif p_action='record_vitals' and (p_payload->>'spo2')::numeric > 100 then
    raise exception 'SpO2 cannot exceed 100 percent.';
  elsif p_action in ('register_patient','update_patient') then
    if p_payload->>'gender' not in ('male','female','other') then raise exception 'Choose a valid gender.'; end if;
    if p_payload->>'date_of_birth' !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then raise exception 'Invalid date of birth.'; end if;
    if p_payload->>'cnic' !~ '^[0-9]{13}$' then raise exception 'Enter 13 CNIC digits.'; end if;
  elsif p_action='book_appointment' then
    start_time := (p_payload->>'scheduled_at')::timestamptz;
    if not isfinite(start_time) or not isfinite((p_payload->>'end_at')::timestamptz)
       or (start_time<=now() and not exists (
           select 1 from security.audit_logs where user_id=auth.uid() and action='command'
           and record_key=p_payload->>'request_id')) then
      raise exception 'Choose a future appointment time.';
    end if;
  elsif p_action='save_test_component' then
    foreach k in array array['critical_low','low','high','critical_high'] loop
      current_limit:=(p_payload->>k)::numeric;
      if current_limit is null then continue; end if;
      if current_limit::text in ('NaN','Infinity','-Infinity') then raise exception 'Laboratory limits must be finite.'; end if;
      if current_limit<previous then raise exception 'Review the ordering of approved limits.'; end if;
      previous:=current_limit;
    end loop;
  end if;
  return security.execute_command_v3(p_schema,p_action,p_payload);
end;
$$;
revoke all on function security.validate_input(text,text),security.validate_staff_input(),
  security.execute_command(text,text,jsonb),security.execute_command_v3(text,text,jsonb)
  from public,anon,authenticated;
notify pgrst,'reload schema';
commit;
