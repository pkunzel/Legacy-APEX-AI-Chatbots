/**
 * @file snapshot-openai.sql
 * @description Saves current package/type/trigger definitions and object grants for recovery.
 * @module openai_deployment
 * @dependencies SQLcl/SQL*Plus, USER_SOURCE, USER_TAB_PRIVS_MADE
 * @notes Read-only. Arguments: expected owner, output SQL file. Review the saved
 *        file before any deployment. Do not overwrite an earlier recovery file.
 */
set sqlblanklines on
whenever sqlerror exit failure rollback
whenever oserror exit failure rollback
set define on
@@check-owner.sql &1
set define on
set echo off
set heading off
set feedback off
set pagesize 0
set linesize 32767
set trimspool on
set verify off
spool "&2"
prompt -- Saved definitions and grants; restore only in the original owner during maintenance.
prompt set define off
prompt set sqlblanklines on
prompt whenever sqlerror exit failure rollback
prompt whenever oserror exit failure rollback
select case when line = 1 then 'create or replace ' end
       || rtrim(text, chr(10) || chr(13))
       || case when line = max(line) over(partition by name, type)
          then chr(10) || '/' end
from user_source
where name in ('CB_AGENT_UTIL', 'CB_MEMORY', 'CB_ADAPTER_OPENAI', 'CB_ADAPTER_CLAUDE',
   'CB_PROVIDER_T', 'CB_OPENAI_PROVIDER_T', 'CB_CLAUDE_PROVIDER_T', 'CB_AGENT',
   'CB_CONVERSATION', 'CB_CHATBOT_CONVERSATIONS_BIU', 'CB_CHATBOT_IMAGES_BIU')
order by case when type in ('PACKAGE', 'TYPE') then 1
              when type in ('PACKAGE BODY', 'TYPE BODY') then 2 else 3 end,
   case name when 'CB_AGENT_UTIL' then 1 when 'CB_MEMORY' then 2
      when 'CB_ADAPTER_OPENAI' then 3 when 'CB_ADAPTER_CLAUDE' then 4
      when 'CB_PROVIDER_T' then 5 when 'CB_OPENAI_PROVIDER_T' then 6
      when 'CB_CLAUDE_PROVIDER_T' then 7 when 'CB_AGENT' then 8
      when 'CB_CONVERSATION' then 9 else 10 end, name, line;
select 'grant ' || privilege || ' on ' || dbms_assert.enquote_name(table_name, false)
       || ' to ' || case when grantee = 'PUBLIC' then 'PUBLIC'
          else dbms_assert.enquote_name(grantee, false) end
       || case when grantable = 'YES' then ' with grant option' end || ';'
from user_tab_privs_made
where table_name in ('CB_AGENT_UTIL', 'CB_MEMORY', 'CB_ADAPTER_OPENAI', 'CB_ADAPTER_CLAUDE',
   'CB_PROVIDER_T', 'CB_OPENAI_PROVIDER_T', 'CB_CLAUDE_PROVIDER_T', 'CB_AGENT',
   'CB_CONVERSATION')
order by table_name, grantee, privilege;
select 'alter trigger ' || dbms_assert.enquote_name(trigger_name, false) ||
       case when status = 'ENABLED' then ' enable;' else ' disable;' end
from user_triggers
where trigger_name in ('CB_CHATBOT_CONVERSATIONS_BIU', 'CB_CHATBOT_IMAGES_BIU')
order by trigger_name;
prompt select name, type, line, position, text from user_errors order by name, type, sequence;
prompt select object_name, object_type, status from user_objects where object_name like 'CB_%';
spool off
set define off
set heading on
set feedback on
set pagesize 100
prompt Verify the saved SQL file is complete, nonempty, and contains the expected original definitions.
