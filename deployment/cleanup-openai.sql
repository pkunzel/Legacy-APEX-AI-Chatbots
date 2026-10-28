/**
 * @file cleanup-openai.sql
 * @description User-run removal of obsolete types and the Claude adapter.
 * @module openai_deployment
 * @dependencies Valid retained packages/triggers; completed audit, saved definitions, paused activity
 * @notes DDL commits implicitly; never uses FORCE. Arguments match install-openai.sql.
 *        Rejects unexpected accessible dependencies before any drop, then rechecks each object.
 */
set sqlblanklines on
whenever sqlerror exit failure rollback
whenever oserror exit failure rollback
set define on
@@check-owner.sql &1
set define on
begin
   if '&2' <> 'AUDIT_COMPLETE' or '&3' <> 'BACKUP_SAVED' or '&4' <> 'ACTIVITY_PAUSED' then
      raise_application_error(-20001, 'Complete audit, backup, and maintenance window first.');
   end if;
end;
/
set define off
@@check-retained.sql
declare
   l_count number;
   /**
    * @procedure drop_checked
    * @description Rechecks dependencies immediately before dropping one obsolete object.
    * @param p_type Whitelisted DDL object kind.
    * @param p_name Whitelisted object name supplied below.
    */
   procedure drop_checked(p_type in varchar2, p_name in varchar2) is
   begin
      select count(*) into l_count from user_objects
      where object_name = p_name and object_type = p_type;
      if l_count = 0 then
         return;
      end if;
      select count(*) into l_count from all_dependencies
      where referenced_owner = sys_context('USERENV', 'SESSION_USER') and referenced_name = p_name
        and not (owner = sys_context('USERENV', 'SESSION_USER') and name = p_name);
      if l_count <> 0 then
         raise_application_error(-20001, 'Unexpected dependencies stop cleanup for ' || p_name);
      end if;
      execute immediate 'drop ' || p_type || ' ' || dbms_assert.simple_sql_name(p_name);
   end;
begin
   select count(*) into l_count from all_dependencies
   where referenced_owner = sys_context('USERENV', 'SESSION_USER')
     and referenced_name in ('CB_PROVIDER_T', 'CB_OPENAI_PROVIDER_T', 'CB_CLAUDE_PROVIDER_T',
        'CB_ADAPTER_CLAUDE')
     and not (owner = sys_context('USERENV', 'SESSION_USER') and
        name in ('CB_PROVIDER_T', 'CB_OPENAI_PROVIDER_T', 'CB_CLAUDE_PROVIDER_T', 'CB_ADAPTER_CLAUDE'));
   if l_count <> 0 then
      raise_application_error(-20001, 'Unexpected accessible dependencies; no objects dropped.');
   end if;
   select count(*) into l_count from all_tab_columns
   where data_type_owner = sys_context('USERENV', 'SESSION_USER')
     and data_type in ('CB_PROVIDER_T', 'CB_OPENAI_PROVIDER_T', 'CB_CLAUDE_PROVIDER_T');
   if l_count <> 0 then
      raise_application_error(-20001, 'Provider types used by table columns; no objects dropped.');
   end if;
   drop_checked('TYPE', 'CB_OPENAI_PROVIDER_T');
   drop_checked('TYPE', 'CB_CLAUDE_PROVIDER_T');
   drop_checked('TYPE', 'CB_PROVIDER_T');
   drop_checked('PACKAGE', 'CB_ADAPTER_CLAUDE');
end;
/
@@check-retained.sql
prompt Obsolete objects removed. Complete APEX/application checks before resuming activity.
