/**
 * @file auto-summary-boundaries.sql
 * @description Controlled provider, embedding, logging, and failure boundaries.
 * @module auto_summary_validation
 * @dependencies Empty disposable CB_AUTO_SUMMARY_TEST schema, chatbot tables
 * @notes Only install through install-auto-summary-fixture.sql. Local APEX API
 *        doubles never contact a provider and do not implement summary logic.
 */
begin
   if sys_context('USERENV', 'SESSION_USER') <> 'CB_AUTO_SUMMARY_TEST'
   or sys_context('USERENV', 'CURRENT_SCHEMA') <> 'CB_AUTO_SUMMARY_TEST' then
      raise_application_error(-20001, 'Test boundaries require CB_AUTO_SUMMARY_TEST.');
   end if;
end;
/

create or replace package cb_auto_summary_test_control as
   gc_summary_prompt constant varchar2(100) := 'AUTO_SUMMARY_FIXTURE_SUMMARY';
   gc_reply constant varchar2(100) := 'Controlled assistant reply';
   gc_summary constant varchar2(100) := '<fixture-summary>';
   g_mode varchar2(30) := 'SUCCESS';
   g_chat_calls number := 0;
   g_summary_calls number := 0;
   g_chat_model varchar2(150);
   g_summary_model varchar2(150);
   g_chat_tokens number;
   g_summary_tokens number;
   g_embedding_calls number := 0;
   g_debug_errors number := 0;
   g_fail_logs boolean := false;
   g_fail_debug boolean := false;
   g_partial_write_seen boolean := false;
   /** @procedure reset @description Resets session-local test controls and counters. */
   procedure reset;
end;
/
create or replace package body cb_auto_summary_test_control as
   procedure reset is
   begin
      g_mode := 'SUCCESS';
      g_chat_calls := 0;
      g_summary_calls := 0;
      g_chat_model := null;
      g_summary_model := null;
      g_chat_tokens := null;
      g_summary_tokens := null;
      g_embedding_calls := 0;
      g_debug_errors := 0;
      g_fail_logs := false;
      g_fail_debug := false;
      g_partial_write_seen := false;
   end;
end;
/

create or replace package apex_debug as
   /** @procedure message @description Accepts production debug output. @param p_message Text. */
   procedure message(p_message in varchar2);
   /** @procedure error @description Counts or rejects error logging. @param p_message Text. */
   procedure error(p_message in varchar2);
end;
/
create or replace package body apex_debug as
   procedure message(p_message in varchar2) is
   begin
      null;
   end;
   procedure error(p_message in varchar2) is
   begin
      cb_auto_summary_test_control.g_debug_errors :=
         cb_auto_summary_test_control.g_debug_errors + 1;
      if cb_auto_summary_test_control.g_fail_debug then
         raise_application_error(-20993, 'Controlled debug logging failure');
      end if;
   end;
end;
/

create or replace package apex_ai as
   /**
    * @function get_vector_embeddings
    * @description Returns a fixed nonzero 384-dimensional vector, without HTTP.
    * @param p_value Text to embed. @param p_service_static_id Embedding service.
    * @returns VECTOR containing 384 ones.
    */
   function get_vector_embeddings(p_value in clob, p_service_static_id in varchar2)
      return vector;
end;
/
create or replace package body apex_ai as
   function get_vector_embeddings(p_value in clob, p_service_static_id in varchar2)
      return vector is
      l_vector vector;
   begin
      cb_auto_summary_test_control.g_embedding_calls :=
         cb_auto_summary_test_control.g_embedding_calls + 1;
      select to_vector('[' || rtrim(rpad('1,', 768, '1,'), ',') || ']', 384, float32)
      into l_vector from dual;
      return l_vector;
   end;
end;
/

create or replace package apex_web_service as
   g_status_code number := 200;
   /** @procedure clear_request_headers @description Accepts header reset commands. */
   procedure clear_request_headers;
   /** @procedure set_request_headers @description Accepts adapter header arguments. */
   procedure set_request_headers(
      p_name_01 in varchar2, p_value_01 in varchar2,
      p_name_02 in varchar2, p_value_02 in varchar2,
      p_name_03 in varchar2 default null, p_value_03 in varchar2 default null,
      p_name_04 in varchar2 default null, p_value_04 in varchar2 default null
   );
   /**
    * @function make_rest_request
    * @description Records real adapter payloads and returns a controlled response.
    * @param p_url Fixture-only URL. @param p_http_method POST. @param p_body Payload.
    * @returns OpenAI or Claude response JSON as CLOB; no network activity occurs.
    */
   function make_rest_request(p_url in varchar2, p_http_method in varchar2, p_body in clob)
      return clob;
end;
/
create or replace package body apex_web_service as
   procedure clear_request_headers is
   begin
      null;
   end;
   procedure set_request_headers(
      p_name_01 in varchar2, p_value_01 in varchar2,
      p_name_02 in varchar2, p_value_02 in varchar2,
      p_name_03 in varchar2 default null, p_value_03 in varchar2 default null,
      p_name_04 in varchar2 default null, p_value_04 in varchar2 default null
   ) is
   begin
      null;
   end;
   function make_rest_request(p_url in varchar2, p_http_method in varchar2, p_body in clob)
      return clob is
      l_request json_object_t := json_object_t.parse(p_body);
      l_blocks json_array_t;
      l_first_block json_object_t;
      l_system_text clob;
      l_is_claude boolean := l_request.has('system');
      l_is_summary boolean;
      l_text varchar2(100);
   begin
      if p_url <> 'http://fixture.invalid/chat' or p_http_method <> 'POST' then
         raise_application_error(-20990, 'Unexpected fixture request');
      end if;
      if l_is_claude then
         l_blocks := l_request.get_array('system');
         l_first_block := json_object_t(l_blocks.get(0));
         l_system_text := l_first_block.get_clob('text');
      else
         l_blocks := l_request.get_array('messages');
         l_first_block := json_object_t(l_blocks.get(0));
         l_system_text := l_first_block.get_clob('content');
      end if;
      l_is_summary := dbms_lob.instr(l_system_text,
         cb_auto_summary_test_control.gc_summary_prompt) > 0;
      g_status_code := 200;
      if l_is_summary then
         cb_auto_summary_test_control.g_summary_calls :=
            cb_auto_summary_test_control.g_summary_calls + 1;
         cb_auto_summary_test_control.g_summary_model := l_request.get_string('model');
         cb_auto_summary_test_control.g_summary_tokens := l_request.get_number('max_tokens');
         if cb_auto_summary_test_control.g_mode = 'PROVIDER_ERROR' then
            g_status_code := 500;
            return to_clob('{"error":"Controlled summary provider failure"}');
         end if;
         l_text := cb_auto_summary_test_control.gc_summary;
      else
         cb_auto_summary_test_control.g_chat_calls :=
            cb_auto_summary_test_control.g_chat_calls + 1;
         cb_auto_summary_test_control.g_chat_model := l_request.get_string('model');
         cb_auto_summary_test_control.g_chat_tokens := l_request.get_number('max_tokens');
         if cb_auto_summary_test_control.g_mode = 'CHAT_ERROR' then
            g_status_code := 500;
            return to_clob('{"error":"Controlled chat provider failure"}');
         end if;
         l_text := cb_auto_summary_test_control.gc_reply;
      end if;
      if l_is_claude then
         return to_clob('{"content":[{"type":"text","text":"' || l_text || '"}]}');
      end if;
      return to_clob('{"choices":[{"message":{"content":"' || l_text || '"}}]}');
   end;
end;
/

create or replace trigger cb_auto_summary_fail_mark
before update of is_summarized on cb_chatbot_conversations
for each row
declare
   l_summary clob;
begin
   if cb_auto_summary_test_control.g_mode = 'PARTIAL_WRITE'
   and :new.is_summarized = 'Y' then
      select current_summary into l_summary from cb_chatbots where id = :new.chatbot_id;
      cb_auto_summary_test_control.g_partial_write_seen :=
         dbms_lob.instr(l_summary, cb_auto_summary_test_control.gc_summary) > 0;
      raise_application_error(-20991, 'Controlled failure after summary write');
   end if;
end;
/

create or replace trigger cb_auto_summary_fail_log
before insert on cb_logs
for each row
begin
   if cb_auto_summary_test_control.g_fail_logs then
      raise_application_error(-20992, 'Controlled CB_LOGS failure');
   end if;
end;
/
