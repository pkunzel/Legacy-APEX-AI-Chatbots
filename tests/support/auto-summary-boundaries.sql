/**
 * @file auto-summary-boundaries.sql
 * @description Controlled OpenAI HTTP, embedding, logging, and failure boundaries.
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
   gc_image_prompt constant varchar2(100) := 'OPENAI_FIXTURE_IMAGE';
   gc_image_term constant varchar2(100) := 'Controlled product image';
   gc_reply constant varchar2(100) := 'Controlled assistant reply';
   gc_summary constant varchar2(100) := '<fixture-summary>';
   g_mode varchar2(30) := 'SUCCESS';
   g_http_calls number := 0;
   g_clear_header_calls number := 0;
   g_authorization varchar2(4000);
   g_content_type varchar2(100);
   g_last_url varchar2(4000);
   g_chat_body clob;
   g_summary_body clob;
   g_image_body clob;
   g_image_calls number := 0;
   g_image_model varchar2(150);
   g_image_tokens number;
   g_response_text clob;
   g_use_raw_response boolean := false;
   g_raw_response clob;
   g_chat_calls number := 0;
   g_summary_calls number := 0;
   g_chat_model varchar2(150);
   g_summary_model varchar2(150);
   g_chat_tokens number;
   g_summary_tokens number;
   g_embedding_input clob;
   g_metadata_response clob := '{"order_id":"45892"}';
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
      g_http_calls := 0;
      g_clear_header_calls := 0;
      g_authorization := null;
      g_content_type := null;
      g_last_url := null;
      g_chat_body := null;
      g_summary_body := null;
      g_image_body := null;
      g_image_calls := 0;
      g_image_model := null;
      g_image_tokens := null;
      g_response_text := null;
      g_use_raw_response := false;
      g_raw_response := null;
      g_chat_calls := 0;
      g_summary_calls := 0;
      g_chat_model := null;
      g_summary_model := null;
      g_chat_tokens := null;
      g_summary_tokens := null;
      g_embedding_input := null;
      g_metadata_response := '{"order_id":"45892"}';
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
      cb_auto_summary_test_control.g_embedding_input := p_value;
      select to_vector('[' || rtrim(rpad('1,', 768, '1,'), ',') || ']', 384, float32)
      into l_vector from dual;
      return l_vector;
   end;
end;
/

create or replace package apex_web_service as
   g_status_code number := 200;
   /** @procedure clear_request_headers @description Clears captured header values before each request. */
   procedure clear_request_headers;
   /** @procedure set_request_headers @description Captures only the fixed JSON and Authorization headers. */
   procedure set_request_headers(
      p_name_01 in varchar2, p_value_01 in varchar2,
      p_name_02 in varchar2, p_value_02 in varchar2
   );
   /**
    * @function make_rest_request
    * @description Records real adapter payloads and returns a controlled response.
    * @param p_url Fixture-only URL. @param p_http_method POST. @param p_body Payload.
    * @returns OpenAI response JSON as CLOB; no network activity occurs.
    */
   function make_rest_request(p_url in varchar2, p_http_method in varchar2, p_body in clob)
      return clob;
end;
/
create or replace package body apex_web_service as
   procedure clear_request_headers is
   begin
      cb_auto_summary_test_control.g_clear_header_calls :=
         cb_auto_summary_test_control.g_clear_header_calls + 1;
      cb_auto_summary_test_control.g_authorization := null;
      cb_auto_summary_test_control.g_content_type := null;
   end;
   procedure set_request_headers(
      p_name_01 in varchar2, p_value_01 in varchar2,
      p_name_02 in varchar2, p_value_02 in varchar2
   ) is
   begin
      if p_name_01 <> 'Content-Type' or p_value_01 <> 'application/json'
      or p_name_02 <> 'Authorization' then
         raise_application_error(-20990, 'Unexpected fixture headers');
      end if;
      cb_auto_summary_test_control.g_content_type := p_value_01;
      cb_auto_summary_test_control.g_authorization := p_value_02;
   end;
   function make_rest_request(p_url in varchar2, p_http_method in varchar2, p_body in clob)
      return clob is
      l_request json_object_t := json_object_t.parse(p_body);
      l_blocks json_array_t;
      l_first_block json_object_t;
      l_system_text clob;
      l_is_summary boolean;
      l_is_image boolean;
      l_text clob;
      l_message json_object_t := json_object_t();
      l_choice json_object_t := json_object_t();
      l_choices json_array_t := json_array_t();
      l_response json_object_t := json_object_t();
   begin
      if p_url not in ('http://fixture.invalid/chat', 'http://fixture.invalid/image')
      or p_http_method <> 'POST' then
         raise_application_error(-20990, 'Unexpected fixture request');
      end if;
      cb_auto_summary_test_control.g_http_calls :=
         cb_auto_summary_test_control.g_http_calls + 1;
      cb_auto_summary_test_control.g_last_url := p_url;
      l_blocks := l_request.get_array('messages');
      l_first_block := json_object_t(l_blocks.get(0));
      l_system_text := l_first_block.get_clob('content');
      l_is_summary := dbms_lob.instr(l_system_text,
         cb_auto_summary_test_control.gc_summary_prompt) > 0;
      l_is_image := dbms_lob.instr(l_system_text,
         cb_auto_summary_test_control.gc_image_prompt) > 0;
      g_status_code := 200;
      if dbms_lob.instr(l_system_text, 'Extract message references.') = 1 then
         l_text := cb_auto_summary_test_control.g_metadata_response;
      elsif l_is_summary then
         cb_auto_summary_test_control.g_summary_calls :=
            cb_auto_summary_test_control.g_summary_calls + 1;
         cb_auto_summary_test_control.g_summary_body := p_body;
         cb_auto_summary_test_control.g_summary_model := l_request.get_string('model');
         cb_auto_summary_test_control.g_summary_tokens := l_request.get_number('max_tokens');
         if cb_auto_summary_test_control.g_mode = 'PROVIDER_ERROR' then
            g_status_code := 500;
            return to_clob('{"error":"Controlled summary provider failure"}');
         end if;
         l_text := cb_auto_summary_test_control.gc_summary;
      elsif l_is_image then
         cb_auto_summary_test_control.g_image_calls :=
            cb_auto_summary_test_control.g_image_calls + 1;
         cb_auto_summary_test_control.g_image_body := p_body;
         cb_auto_summary_test_control.g_image_model := l_request.get_string('model');
         cb_auto_summary_test_control.g_image_tokens := l_request.get_number('max_tokens');
         if cb_auto_summary_test_control.g_mode = 'IMAGE_ERROR' then
            g_status_code := 500;
            return to_clob('{"error":"Controlled image provider failure"}');
         end if;
         l_text := cb_auto_summary_test_control.gc_image_term;
      else
         cb_auto_summary_test_control.g_chat_calls :=
            cb_auto_summary_test_control.g_chat_calls + 1;
         cb_auto_summary_test_control.g_chat_body := p_body;
         cb_auto_summary_test_control.g_chat_model := l_request.get_string('model');
         cb_auto_summary_test_control.g_chat_tokens := l_request.get_number('max_tokens');
         if cb_auto_summary_test_control.g_mode = 'CHAT_ERROR' then
            g_status_code := 500;
            return to_clob('{"error":"Controlled chat provider failure"}');
         end if;
         l_text := cb_auto_summary_test_control.gc_reply;
      end if;
      if cb_auto_summary_test_control.g_use_raw_response then
         return cb_auto_summary_test_control.g_raw_response;
      end if;
      if cb_auto_summary_test_control.g_response_text is not null then
         l_text := cb_auto_summary_test_control.g_response_text;
      end if;
      l_message.put('content', l_text);
      l_choice.put('message', l_message);
      l_choices.append(l_choice);
      l_response.put('choices', l_choices);
      return l_response.to_clob();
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
