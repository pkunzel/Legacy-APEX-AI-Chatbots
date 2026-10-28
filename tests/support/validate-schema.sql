/**
 * @file validate-schema.sql
 * @description Rejects validation outside the compiled disposable test schema.
 * @module openai_validation
 * @dependencies CB_AUTO_SUMMARY_TEST fixture
 * @notes Read-only guard; validates both session identity and current schema.
 */
declare
   l_invalid_count number;
begin
   if sys_context('USERENV', 'SESSION_USER') <> 'CB_AUTO_SUMMARY_TEST'
   or sys_context('USERENV', 'CURRENT_SCHEMA') <> 'CB_AUTO_SUMMARY_TEST' then
      raise_application_error(-20001, 'Validation requires CB_AUTO_SUMMARY_TEST.');
   end if;
   select count(*) into l_invalid_count from user_objects where status <> 'VALID';
   if l_invalid_count <> 0 then
      raise_application_error(-20001, 'Inspect USER_ERRORS and compile the fixture first.');
   end if;
end;
/
