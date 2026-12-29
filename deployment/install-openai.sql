/**
 * @file install-openai.sql
 * @description User-run replacement of OpenAI packages and the cleaned conversation body.
 * @module openai_deployment
 * @dependencies Existing CLOB installation, completed caller/model audit and saved definitions
 * @notes DDL commits implicitly. Arguments: expected owner, AUDIT_COMPLETE,
 *        BACKUP_SAVED, ACTIVITY_PAUSED. No type drops or model-row edits.
 */
set sqlblanklines on
whenever sqlerror exit failure rollback
whenever oserror exit failure rollback
set define on
@@check-owner.sql &1
set define on
declare
   l_count number;
begin
   if '&2' <> 'AUDIT_COMPLETE' or '&3' <> 'BACKUP_SAVED' or '&4' <> 'ACTIVITY_PAUSED' then
      raise_application_error(-20001, 'Complete caller/model audit, backup, and maintenance window first.');
   end if;
   select count(*) into l_count from user_tab_columns
   where table_name = 'CB_CHATBOT_CONVERSATIONS' and column_name = 'MESSAGE' and data_type = 'CLOB';
   if l_count <> 1 then
      raise_application_error(-20001, 'Existing CLOB MESSAGE installation required.');
   end if;
   select count(*) into l_count from user_triggers
    where trigger_name = 'CB_CHATBOT_CONVERSATIONS_BIU' and status = 'ENABLED';
   if l_count <> 1 then
      raise_application_error(-20001, 'Expected enabled conversation trigger before replacement.');
   end if;
   select count(*) into l_count from user_tab_columns
    where table_name = 'CB_CHATBOT_CONVERSATIONS' and column_name = 'MESSAGE_METADATA';
   if l_count = 0 then
      execute immediate 'alter table cb_chatbot_conversations add (message_metadata clob '
         || 'constraint cb_conv_metadata_json check (message_metadata is json strict with unique keys))';
   else
      select count(*) into l_count from user_tab_columns c
       where c.table_name = 'CB_CHATBOT_CONVERSATIONS' and c.column_name = 'MESSAGE_METADATA'
         and c.data_type = 'CLOB' and c.nullable = 'Y'
         and exists (select 1 from user_constraints k where k.table_name = c.table_name
                      and k.constraint_name = 'CB_CONV_METADATA_JSON' and k.status = 'ENABLED');
      if l_count <> 1 then
         raise_application_error(-20001, 'Review incompatible MESSAGE_METADATA definition.');
      end if;
   end if;
end;
/
set define off
@@"../database objects/packages/cb_agent_util.sql"
@@"../database objects/package bodies/cb_agent_util.plb"
@@"../database objects/packages/cb_memory.sql"
@@"../database objects/package bodies/cb_memory.plb"
@@"../database objects/packages/cb_adapter_openai.sql"
@@"../database objects/package bodies/cb_adapter_openai.plb"
@@"../database objects/packages/cb_agent.sql"
@@"../database objects/package bodies/cb_agent.plb"


alter package cb_conversation compile specification reuse settings;
@@"../database objects/package bodies/cb_conversation.plb"
@@"../database objects/triggers/cb_chatbot_conversations_biu.sql"
alter trigger cb_chatbot_images_biu compile;
@@check-retained.sql
prompt Packages replaced. Keep activity paused; run cleanup-openai.sql after dependency review.
