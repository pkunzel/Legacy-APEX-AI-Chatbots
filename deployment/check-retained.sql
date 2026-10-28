/**
 * @file check-retained.sql
 * @description Reports retained compilation errors and rejects invalid/missing objects.
 * @module openai_deployment
 * @dependencies Application owner; five packages and two triggers
 * @notes Read-only; obsolete objects may be invalid until cleanup.
 */
select name, type, line, position, text from user_errors
where name in ('CB_AGENT_UTIL', 'CB_ADAPTER_OPENAI', 'CB_MEMORY', 'CB_AGENT',
   'CB_CONVERSATION', 'CB_CHATBOT_CONVERSATIONS_BIU', 'CB_CHATBOT_IMAGES_BIU')
order by name, type, sequence;
select object_name, object_type, status from user_objects
where object_name in ('CB_AGENT_UTIL', 'CB_ADAPTER_OPENAI', 'CB_MEMORY', 'CB_AGENT',
   'CB_CONVERSATION', 'CB_CHATBOT_CONVERSATIONS_BIU', 'CB_CHATBOT_IMAGES_BIU')
order by object_name, object_type;
declare
   l_count number;
begin
   select count(*) into l_count from user_objects
   where object_name in ('CB_AGENT_UTIL', 'CB_ADAPTER_OPENAI', 'CB_MEMORY', 'CB_AGENT',
      'CB_CONVERSATION') and object_type in ('PACKAGE', 'PACKAGE BODY') and status = 'VALID';
   if l_count <> 10 then
      raise_application_error(-20001, 'Retained packages are missing or invalid; inspect USER_ERRORS.');
   end if;
   select count(*) into l_count from user_objects
   where object_name in ('CB_CHATBOT_CONVERSATIONS_BIU', 'CB_CHATBOT_IMAGES_BIU')
     and object_type = 'TRIGGER' and status = 'VALID';
   if l_count <> 2 then
      raise_application_error(-20001, 'Retained triggers are missing or invalid.');
   end if;
end;
/
