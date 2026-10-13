/**
 * @file install-auto-summary-fixture.sql
 * @description Installs real chatbot sources with deterministic APEX boundaries
 *              in an empty disposable Oracle 26ai schema.
 * @module auto_summary_validation
 * @dependencies Oracle 26ai, SQLcl/SQL*Plus, CREATE TABLE/PROCEDURE/TYPE/TRIGGER
 * @notes User-run installation DDL commits implicitly. Never run in the app schema.
 *        Refuses any session other than an empty CB_AUTO_SUMMARY_TEST owner.
 */
set define off
set serveroutput on
set sqlblanklines on
whenever sqlerror exit failure rollback

select sys_context('USERENV', 'SESSION_USER') as session_user,
       sys_context('USERENV', 'CURRENT_SCHEMA') as current_schema
from dual;

declare
   l_object_count number;
begin
   if sys_context('USERENV', 'SESSION_USER') <> 'CB_AUTO_SUMMARY_TEST'
   or sys_context('USERENV', 'CURRENT_SCHEMA') <> 'CB_AUTO_SUMMARY_TEST' then
      raise_application_error(-20001, 'Connect as the disposable CB_AUTO_SUMMARY_TEST owner.');
   end if;

   select count(*) into l_object_count from user_objects;
   if l_object_count <> 0 then
      raise_application_error(-20001, 'Fixture installation requires an empty schema.');
   end if;
end;
/

@@"../database objects/tables/cb_ai_models.sql"
@@"../database objects/tables/cb_chatbots.sql"
@@"../database objects/tables/cb_chatbot_conversations.sql"
@@"../database objects/tables/cb_chatbot_images.sql"
@@"../database objects/tables/cb_chatbot_archives.sql"
@@"../database objects/tables/cb_logs.sql"

@@support/auto-summary-boundaries.sql

@@"../database objects/packages/cb_agent_util.sql"
@@"../database objects/packages/cb_memory.sql"
@@"../database objects/packages/cb_adapter_openai.sql"
@@"../database objects/packages/cb_adapter_claude.sql"
@@"../database objects/types/cb_provider_t.sql"
@@"../database objects/types/cb_openai_provider_t.sql"
@@"../database objects/types/cb_claude_provider_t.sql"
@@"../database objects/packages/cb_agent.sql"
@@"../database objects/packages/cb_conversation.sql"
@@"../database objects/package bodies/cb_agent_util.plb"
@@"../database objects/package bodies/cb_memory.plb"
@@"../database objects/package bodies/cb_adapter_openai.plb"
@@"../database objects/package bodies/cb_adapter_claude.plb"
@@"../database objects/type bodies/cb_openai_provider_t.plb"
@@"../database objects/type bodies/cb_claude_provider_t.plb"
@@"../database objects/package bodies/cb_agent.plb"
@@"../database objects/package bodies/cb_conversation.plb"
@@"../database objects/triggers/cb_chatbot_conversations_biu.sql"
@@"../database objects/triggers/cb_chatbot_images_biu.sql"

select name, type, line, position, text
from user_errors
order by name, type, sequence;

declare
   l_invalid_count number;
begin
   select count(*) into l_invalid_count
   from user_objects where status <> 'VALID';
   if l_invalid_count <> 0 then
      raise_application_error(-20001, 'Invalid fixture objects; inspect USER_ERRORS.');
   end if;
   dbms_output.put_line('Fixture compiled. Run @tests/auto-summary-validation.sql.');
end;
/
