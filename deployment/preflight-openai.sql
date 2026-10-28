/**
 * @file preflight-openai.sql
 * @description Reports model configuration and potential callers before API reduction.
 * @module openai_deployment
 * @dependencies SQLcl/SQL*Plus, application owner, accessible dictionary views
 * @notes Read-only; argument 1 is the expected owner. Does not print credentials,
 *        endpoints, source text, or job actions. External/APEX audit remains manual.
 */
set sqlblanklines on
whenever sqlerror exit failure rollback
whenever oserror exit failure rollback
set define on
@@check-owner.sql &1

prompt Model signatures: review every selectable chat model and configured image model.
select id, signature_type, max_tokens, exclude_from_chat_option,
       case when upper(trim(signature_type)) in
          ('OPENAI', 'OPENAI_COMPATIBLE', 'OPENAI_COMPAT')
          then 'SUPPORTED' else 'REJECTED' end as compatibility
from cb_ai_models order by id;
select b.id as chatbot_id, b.image_llm_model_id, m.signature_type,
       case when m.id is not null and upper(trim(m.signature_type)) in
          ('OPENAI', 'OPENAI_COMPATIBLE', 'OPENAI_COMPAT')
          then 'SUPPORTED' else 'REJECTED' end as image_compatibility
from cb_chatbots b left join cb_ai_models m on m.id = b.image_llm_model_id
order by b.id;

prompt Accessible dependencies: review overloads, constants, and HTTP helper callers.
select owner, name, type, referenced_name, referenced_type
from all_dependencies
where referenced_owner = sys_context('USERENV', 'SESSION_USER')
  and referenced_name in ('CB_AGENT', 'CB_AGENT_UTIL', 'CB_ADAPTER_CLAUDE',
      'CB_PROVIDER_T', 'CB_OPENAI_PROVIDER_T', 'CB_CLAUDE_PROVIDER_T')
order by owner, name, type, referenced_name;

prompt Source hit locations only: inspect the actual callers privately, including dynamic SQL.
select owner, name, type, line
from all_source
where regexp_like(text,
   'CB_AGENT|CB_AGENT_UTIL|CB_ADAPTER_CLAUDE|CB_(OPENAI_|CLAUDE_)?PROVIDER_T', 'i')
order by owner, name, type, line;

prompt Scheduler jobs and programs: inspect matching actions privately, and review chains.
select owner, job_name, job_type, program_owner, program_name, enabled
from all_scheduler_jobs
where regexp_like(job_action, 'CB_AGENT|CB_AGENT_UTIL|CB_.*PROVIDER_T|CB_ADAPTER_CLAUDE', 'i')
   or owner = sys_context('USERENV', 'SESSION_USER')
order by owner, job_name;
select owner, program_name, program_type, enabled
from all_scheduler_programs
where regexp_like(program_action, 'CB_AGENT|CB_AGENT_UTIL|CB_.*PROVIDER_T|CB_ADAPTER_CLAUDE', 'i')
   or owner = sys_context('USERENV', 'SESSION_USER')
order by owner, program_name;
select job from user_jobs
where regexp_like(what, 'CB_AGENT|CB_AGENT_UTIL|CB_.*PROVIDER_T|CB_ADAPTER_CLAUDE', 'i');

prompt Grants and synonyms: accessible objects only; coordinate wider audits with the owner/DBA.
select grantee, table_name, privilege, grantable
from user_tab_privs_made
where table_name in ('CB_AGENT', 'CB_AGENT_UTIL', 'CB_ADAPTER_CLAUDE',
   'CB_PROVIDER_T', 'CB_OPENAI_PROVIDER_T', 'CB_CLAUDE_PROVIDER_T')
order by table_name, grantee, privilege;
select owner, synonym_name, table_owner, table_name, db_link
from all_synonyms
where table_owner = sys_context('USERENV', 'SESSION_USER')
  and table_name in ('CB_AGENT', 'CB_AGENT_UTIL', 'CB_ADAPTER_CLAUDE',
     'CB_PROVIDER_T', 'CB_OPENAI_PROVIDER_T', 'CB_CLAUDE_PROVIDER_T')
order by owner, synonym_name;

select object_name, object_type, status
from user_objects where object_name like 'CB\_%' escape '\'
order by object_name, object_type;
select name, type, line, position, text from user_errors
where name like 'CB\_%' escape '\' order by name, type, sequence;
prompt PENDING: inspect separately maintained APEX processes, dynamic actions, shared components,
prompt automation code, ORDS handlers, remote callers and integrations. Metadata is not proof of absence.
prompt Migrate direct-parameter callers to an equivalent CB_AI_MODELS row and model-ID API.
prompt Record completed audit findings before invoking install-openai.sql.
