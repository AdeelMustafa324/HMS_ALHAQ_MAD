-- Read-only catalog checks for HMS revision 127. A refund is an approved
-- finance.approvals row of kind refund. The staff directory exposes roles as text[].
-- Expenses and a surgical theatre roster/checklist have no current schema contract.
with expected(schema_name,table_name,column_name,expected_type) as (values
  ('clinical','clinical_order_items','quantity','numeric(14,4)'),
  ('finance','invoice_items','quantity','numeric(14,4)'),
  ('patient','appointments','scheduled_at','timestamp with time zone'),
  ('security','audit_logs','changes','jsonb'),
  ('clinical','clinical_notes','diagnosis_data','jsonb'),
  ('patient','encounters','patient_id','uuid'),
  ('patient','encounters','started_at','timestamp with time zone'),
  ('patient','encounters','token_number','integer'),
  ('finance','invoice_items','unit_price','numeric(14,2)'),
  ('laboratory','lab_results','version_number','integer'),
  ('patient','patients','cnic','text'),
  ('patient','patients','date_of_birth','date'),
  ('patient','patients','full_name','text'),
  ('patient','patients','id','uuid'),
  ('patient','patients','mr_number','text'),
  ('patient','patients','phone','text'),
  ('finance','payments','amount','numeric(14,2)'),
  ('security','profiles','department_id','uuid'),
  ('security','profiles','id','uuid'),
  ('security','profiles','roles','text[]'),
  ('hospital','services','price','numeric(14,2)'),
  ('hospital','services','test_config','jsonb'),
  ('hospital','rooms','room_number','integer'),
  ('security','doctors','specialization','text'),
  ('security','profiles','phone','text'),
  ('security','staff_directory','roles','text[]'),
  ('security','audit_logs','user_id','uuid'),
  ('clinical','clinical_notes','recipient_id','uuid'),
  ('clinical','clinical_notes','accepted_at','timestamp with time zone'),
  ('clinical','clinical_order_items','service_id','uuid'),
  ('clinical','clinical_order_items','assigned_to','uuid'),
  ('clinical','clinical_orders','reviewer_id','uuid'),
  ('clinical','dose_review_board','mr_number','text'),
  ('finance','approvals','amount','numeric(14,2)')
), checked as (
  select e.*,format_type(a.atttypid,a.atttypmod) as actual_type
  from expected e left join pg_attribute a
    on a.attrelid=to_regclass(format('%I.%I',e.schema_name,e.table_name))
    and a.attname=e.column_name and not a.attisdropped
)
select *,case when actual_type is null then 'MISSING'
              when actual_type=expected_type then 'CORRECT' else 'WRONG' end as result
from checked order by schema_name,table_name,column_name;
