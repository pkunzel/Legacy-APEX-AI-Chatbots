/**
 * @file check-owner.sql
 * @description Guards user-run deployment against the wrong database owner.
 * @module openai_deployment
 * @dependencies SQLcl/SQL*Plus; expected owner is argument 1
 * @notes Read-only. Requires session user and current schema to match exactly.
 */
set define on
select sys_context('USERENV', 'SESSION_USER') as session_user,
       sys_context('USERENV', 'CURRENT_SCHEMA') as current_schema
from dual;
begin
   if sys_context('USERENV', 'SESSION_USER') in ('SYS', 'SYSTEM')
   or sys_context('USERENV', 'SESSION_USER') <> '&1'
   or sys_context('USERENV', 'CURRENT_SCHEMA') <> '&1' then
      raise_application_error(-20001, 'Connect as the expected application owner.');
   end if;
end;
/
set define off
