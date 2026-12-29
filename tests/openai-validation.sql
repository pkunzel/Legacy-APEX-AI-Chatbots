/**
 * @file openai-validation.sql
 * @description Exercises direct OpenAI calls using real packages and captured HTTP.
 * @module openai_validation
 * @dependencies install-auto-summary-fixture.sql in CB_AUTO_SUMMARY_TEST
 * @notes No DDL, commits, network calls, or production credentials.
 *        All fixture DML is rolled back; counters remain session-local.
 */
set define off
set serveroutput on
set sqlblanklines on
whenever sqlerror exit failure rollback
whenever oserror exit failure rollback
@@support/validate-schema.sql

declare
   l_model_id number;
   l_image_model_id number;
   l_bot_id number;
   l_other_bot_id number;
   l_user_id number;
   l_assistant_id number;
   l_text clob;
   l_long_text clob;
   l_response clob;
   l_request json_object_t;
   l_messages json_array_t;
   l_message json_object_t;
   l_recall json_array_t;
   l_recall_message json_object_t;
   l_count number;
   l_http_calls number;
   l_assertions pls_integer := 0;
   l_error_seen boolean;

   procedure assert_true(p_condition in boolean, p_description in varchar2) is
   begin
      if p_condition is null or not p_condition then
         raise_application_error(-20999, 'FAIL: ' || p_description);
      end if;
      l_assertions := l_assertions + 1;
   end;

   procedure reset_bot is
   begin
      cb_auto_summary_test_control.reset;
      delete from cb_chatbot_conversations where chatbot_id = l_bot_id;
      delete from cb_logs where chatbot_id = l_bot_id;
      update cb_chatbots set prompt = 'CHAT_PROMPT_MARKER',
         global_context = null, current_summary = null,
         summary_prompt = cb_auto_summary_test_control.gc_summary_prompt,
         image_definition_prompt = cb_auto_summary_test_control.gc_image_prompt
      where id = l_bot_id;
      update cb_ai_models set signature_type = 'OPENAI', max_tokens = 512,
         api_key = 'fixture-not-a-secret', model = 'fixture-chat-model'
      where id = l_model_id;
      update cb_ai_models set signature_type = 'OPENAI', max_tokens = 256,
         api_key = 'fixture-image-key', model = 'fixture-image-model'
      where id = l_image_model_id;
   end;

   procedure seed(p_count in pls_integer) is
   begin
      for i in 1 .. p_count loop
         insert into cb_chatbot_conversations(chatbot_id, role, message)
         values(l_bot_id, case when mod(i, 2) = 1 then 'user' else 'assistant' end,
            'Seed ' || i);
      end loop;
      select max(id) into l_user_id from cb_chatbot_conversations
      where chatbot_id = l_bot_id and role = 'user';
   end;

   function chat(p_override in number default null) return clob is
   begin
      return cb_agent.get_text_response(
         p_model_id => l_model_id, p_bot_id => l_bot_id,
         p_current_message_id => l_user_id, p_max_tokens => p_override
      );
   end;

   procedure check_summary_tokens(
      p_model_tokens in number, p_override in number, p_expected in number
   ) is
   begin
      reset_bot;
      seed(12);
      update cb_ai_models set max_tokens = p_model_tokens where id = l_model_id;
      cb_agent.create_summary(p_model_id => l_model_id, p_bot_id => l_bot_id,
         p_max_tokens => p_override);
      assert_true(cb_auto_summary_test_control.g_summary_tokens = p_expected,
         'Manual summary token precedence');
      select count(*) into l_count from cb_chatbot_conversations
      where chatbot_id = l_bot_id and is_summarized = 'N';
      assert_true(l_count = 10, 'Manual summary retains ten rows');
   end;

   procedure check_image_failure(p_mode in varchar2, p_raw in clob default null) is
   begin
      reset_bot;
      seed(2);
      cb_auto_summary_test_control.g_mode := p_mode;
      if p_mode = 'RAW' then
         cb_auto_summary_test_control.g_use_raw_response := true;
         cb_auto_summary_test_control.g_raw_response := p_raw;
      end if;
      cb_agent.populate_latest_image_definition(l_bot_id);
      select count(*) into l_count from cb_logs
      where chatbot_id = l_bot_id
      and location = 'cb_agent.populate_latest_image_definition';
      assert_true(l_count = 1, 'Image failure is logged without raising: ' || p_mode);
      select count(*) into l_count from cb_chatbot_conversations
      where chatbot_id = l_bot_id and role = 'assistant'
      and (image_search_term is not null or image_search_term_embedding is not null);
      assert_true(l_count = 0, 'Image failure leaves metadata empty');
   end;

   procedure check_parse(p_raw in clob, p_expected_prefix in varchar2) is
   begin
      cb_auto_summary_test_control.g_use_raw_response := true;
      cb_auto_summary_test_control.g_raw_response := p_raw;
      l_response := chat;
      assert_true(dbms_lob.substr(l_response, length(p_expected_prefix), 1) =
         p_expected_prefix, 'OpenAI response parsing: ' || p_expected_prefix);
   end;

begin
   savepoint cb_openai_fixture;
   insert into cb_ai_models(name, signature_type, url, api_key, model, max_tokens)
   values('OpenAI validation chat', 'OPENAI', 'http://fixture.invalid/chat',
      'fixture-not-a-secret', 'fixture-chat-model', 512)
   returning id into l_model_id;
   insert into cb_ai_models(name, signature_type, url, api_key, model, max_tokens)
   values('OpenAI validation image', 'OPENAI', 'http://fixture.invalid/image',
      'fixture-image-key', 'fixture-image-model', 256)
   returning id into l_image_model_id;
   insert into cb_chatbots(name, prompt, summary_prompt,
      image_definition_prompt, image_llm_model_id)
   values('OpenAI validation bot', 'CHAT_PROMPT_MARKER',
      cb_auto_summary_test_control.gc_summary_prompt,
      cb_auto_summary_test_control.gc_image_prompt, l_image_model_id)
   returning id into l_bot_id;
   insert into cb_chatbots(name, prompt, image_llm_model_id)
   values('OpenAI validation other bot', 'Other instructions', l_image_model_id)
   returning id into l_other_bot_id;

   reset_bot;
   seed(1);
   l_response := chat(77);
   assert_true(cb_auto_summary_test_control.g_chat_tokens = 77,
      'Explicit chat override takes precedence');
   l_response := chat;
   assert_true(cb_auto_summary_test_control.g_chat_tokens = 512,
      'Chat uses model limit');
   update cb_ai_models set max_tokens = null where id = l_model_id;
   l_response := chat;
   assert_true(cb_auto_summary_test_control.g_chat_tokens = 10000,
      'Chat falls back to 10000');
   assert_true(cb_auto_summary_test_control.g_authorization = 'Bearer fixture-not-a-secret',
      'Raw fixture credential gains Bearer');
   update cb_ai_models set api_key = '  bEaReR fixture-prefixed-key  ' where id = l_model_id;
   l_response := chat;
   assert_true(cb_auto_summary_test_control.g_authorization = 'bEaReR fixture-prefixed-key',
      'Existing case-insensitive Bearer prefix survives trim');
   assert_true(cb_auto_summary_test_control.g_clear_header_calls =
      cb_auto_summary_test_control.g_http_calls
      and cb_auto_summary_test_control.g_content_type = 'application/json',
      'Every HTTP request clears headers and sets JSON Content-Type');
   select count(*) into l_count from cb_chatbot_conversations where chatbot_id = l_bot_id;
   assert_true(l_count = 1, 'Agent text generation performs no conversation DML');
   dbms_output.put_line('PASS chat tokens and Authorization (fixture credentials only)');

   for rec in (
      select ' openai ' signature_type from dual union all
      select ' OpenAI_Compatible ' from dual union all
      select ' openai_compat ' from dual
   ) loop
      update cb_ai_models set signature_type = rec.signature_type where id = l_model_id;
      l_response := chat;
      assert_true(dbms_lob.compare(l_response, to_clob(cb_auto_summary_test_control.gc_reply)) = 0,
         'Supported signature alias');
   end loop;
   for rec in (
      select 'CLAUDE' signature_type from dual union all
      select 'ANTHROPIC' from dual union all select 'OTHER' from dual union all
      select '   ' from dual
   ) loop
      update cb_ai_models set signature_type = rec.signature_type where id = l_model_id;
      l_http_calls := cb_auto_summary_test_control.g_http_calls;
      l_error_seen := false;
      begin
         l_response := chat;
      exception
         when others then
            l_error_seen := sqlcode = -20001 and
               instr(sqlerrm, 'Unsupported bot provider signature type') > 0;
      end;
      assert_true(l_error_seen and cb_auto_summary_test_control.g_http_calls = l_http_calls,
         'Unsupported or blank signature rejected before HTTP');
      l_error_seen := false;
      begin
         cb_agent.create_summary(l_model_id, l_bot_id);
      exception
         when others then
            l_error_seen := sqlcode = -20001;
      end;
      assert_true(l_error_seen and cb_auto_summary_test_control.g_http_calls = l_http_calls,
         'Invalid summary configuration rejected even without eligible rows');
   end loop;
   -- Real table DDL forbids SQL NULL; whitespace above tests normalized NULL in CB_AGENT.
   l_error_seen := false;
   begin
      update cb_ai_models set signature_type = null where id = l_model_id;
   exception
      when others then
         l_error_seen := sqlcode = -1407;
   end;
   assert_true(l_error_seen and cb_auto_summary_test_control.g_http_calls = l_http_calls,
      'SQL NULL signature rejected by table before HTTP');
   dbms_output.put_line('PASS supported aliases and pre-HTTP signature rejection');

   check_summary_tokens(512, 77, 77);
   check_summary_tokens(512, null, 512);
   check_summary_tokens(null, null, 10000);
   reset_bot;
   seed(28);
   update cb_ai_models set max_tokens = null where id = l_model_id;
   cb_conversation.submit_turn(l_model_id, l_bot_id, 'Threshold question', p_max_tokens => 77);
   assert_true(cb_auto_summary_test_control.g_chat_tokens = 77 and
      cb_auto_summary_test_control.g_summary_tokens = 10000,
      'Automatic summary omits chat override and uses fallback');
   dbms_output.put_line('PASS manual and automatic summary token precedence');

   reset_bot;
   cb_conversation.submit_turn(l_model_id, l_bot_id, 'Order 45892');
   select count(*) into l_count from cb_chatbot_conversations
    where chatbot_id = l_bot_id and json_value(message_metadata, '$.order_id') = '45892'
      and message_embedding is not null;
   assert_true(l_count = 2 and dbms_lob.compare(cb_auto_summary_test_control.g_embedding_input,
      to_clob(cb_auto_summary_test_control.gc_reply) || chr(10) || '{"order_id":"45892"}') = 0,
      'Both speakers enriched and embedding input includes metadata');
   update cb_chatbot_conversations set message_metadata = '{"order_id":"77"}'
    where chatbot_id = l_bot_id and role = 'user';
   assert_true(dbms_lob.compare(cb_auto_summary_test_control.g_embedding_input,
      to_clob('Order 45892') || chr(10) || '{"order_id":"77"}') = 0,
      'Metadata-only update refreshes embedding without changing original text');
   reset_bot;
   cb_auto_summary_test_control.g_metadata_response := 'invalid JSON';
   cb_conversation.submit_turn(l_model_id, l_bot_id, 'No references');
   select count(*) into l_count from cb_chatbot_conversations
    where chatbot_id = l_bot_id and message_metadata is null and message_embedding is not null;
   assert_true(l_count = 2 and dbms_lob.compare(cb_auto_summary_test_control.g_embedding_input,
      to_clob(cb_auto_summary_test_control.gc_reply)) = 0, 'Malformed metadata falls back to raw text');
   dbms_output.put_line('PASS enriched embeddings and text fallback');

   reset_bot;
   update cb_chatbots set global_context = 'GLOBAL_CONTEXT_MARKER',
      current_summary = 'RUNNING_SUMMARY_MARKER' where id = l_bot_id;
   for i in 1 .. 16 loop
      if i = 8 then
         insert into cb_chatbot_conversations(chatbot_id, role, message, is_summarized)
         values(l_other_bot_id, 'user', 'INTERLEAVED_OTHER_BOT', 'Y');
      end if;
      insert into cb_chatbot_conversations(chatbot_id, role, message, is_summarized)
      values(l_bot_id, case when mod(i, 2) = 1 then 'user' else 'assistant' end,
         'Recalled ' || i || ' "quoted" ' || chr(10), 'Y');
   end loop;
   insert into cb_chatbot_conversations(chatbot_id, role, message, is_summarized)
   values(l_other_bot_id, 'user', 'OTHER_BOT_MEMORY_MARKER', 'Y');
   insert into cb_chatbot_conversations(chatbot_id, role, message)
   values(l_bot_id, 'system', 'EXCLUDED_SYSTEM_HISTORY');
   insert into cb_chatbot_conversations(chatbot_id, role, message)
   values(l_bot_id, 'assistant', 'LIVE_ASSISTANT_MARKER');
   l_long_text := to_clob(rpad('x', 20000, 'x')) || rpad('y', 20000, 'y') || 'LONG_TEXT_END';
   insert into cb_chatbot_conversations(chatbot_id, role, message)
   values(l_bot_id, 'user', l_long_text) returning id into l_user_id;
   l_response := chat;
   l_request := json_object_t.parse(cb_auto_summary_test_control.g_chat_body);
   l_messages := l_request.get_array('messages');
   assert_true(l_messages.get_size = 3, 'System context plus two live messages; no duplicate user');
   l_message := json_object_t(l_messages.get(0));
   l_text := l_message.get_clob('content');
   assert_true(l_message.get_string('role') = 'system'
      and dbms_lob.instr(l_text, 'CHAT_PROMPT_MARKER') <
          dbms_lob.instr(l_text, 'GLOBAL_CONTEXT_MARKER')
      and dbms_lob.instr(l_text, 'GLOBAL_CONTEXT_MARKER') <
          dbms_lob.instr(l_text, 'RUNNING_SUMMARY_MARKER')
      and dbms_lob.instr(l_text, 'RUNNING_SUMMARY_MARKER') <
          dbms_lob.instr(l_text, 'Recalled conversation memory'),
      'Prompt, global context, summary, recall ordering');
   assert_true(dbms_lob.instr(l_text, 'Preserve the recorded speaker roles') > 0
      and dbms_lob.instr(l_text, 'OTHER_BOT_MEMORY_MARKER') = 0
      and dbms_lob.instr(l_text, 'EXCLUDED_SYSTEM_HISTORY') = 0
      and dbms_lob.instr(l_text, 'LIVE_ASSISTANT_MARKER') = 0,
      'Recall attribution, bot isolation, and live/history separation');
   -- The recalled JSON array follows the attribution paragraph in the system message.
   l_recall := json_array_t.parse(dbms_lob.substr(l_text, 30000, dbms_lob.instr(l_text, '[{')));
   assert_true(l_recall.get_size = 6, 'Five adjacent hits expand to six distinct summarized rows');
   for i in 0 .. 5 loop
      l_recall_message := json_object_t(l_recall.get(i));
      assert_true(l_recall_message.get_string('role') =
         case when mod(i + 11, 2) = 1 then 'user' else 'assistant' end
         and dbms_lob.compare(l_recall_message.get_clob('content'),
            to_clob('Recalled ' || (i + 11) || ' "quoted" ' || chr(10))) = 0,
         'Recalled speaker and escaped content in ID order');
   end loop;
   -- Leave only one eligible hit. Both adjacent rows still provide context.
   update cb_chatbot_conversations set message_embedding = null
    where chatbot_id = l_bot_id and is_summarized = 'Y'
      and dbms_lob.instr(message, 'Recalled 8 ') = 0;
   declare
      l_query cb_chatbot_conversations.message_embedding%type;
   begin
      select message_embedding into l_query from cb_chatbot_conversations where id = l_user_id;
      l_recall := json_array_t.parse(cb_memory.get_recalled_messages(l_bot_id, l_query, 1));
      assert_true(l_recall.get_size = 3, 'One hit has both neighbors');
      for i in 0 .. 2 loop
         l_recall_message := json_object_t(l_recall.get(i));
         assert_true(dbms_lob.instr(l_recall_message.get_clob('content'),
            'Recalled ' || (7 + i) || ' ') = 1, 'Immediate neighbors in chronological order');
      end loop;
   end;
   l_message := json_object_t(l_messages.get(1));
   assert_true(l_message.get_string('role') = 'assistant' and
      l_message.get_string('content') = 'LIVE_ASSISTANT_MARKER', 'Live assistant attribution');
   l_message := json_object_t(l_messages.get(2));
   assert_true(l_message.get_string('role') = 'user' and
      dbms_lob.compare(l_message.get_clob('content'), l_long_text) = 0,
      'Complete user CLOB exceeds 32767 in HTTP payload');
   cb_auto_summary_test_control.g_response_text := l_long_text;
   cb_conversation.submit_turn(l_model_id, l_bot_id, 'Long reply question');
   select message into l_text from cb_chatbot_conversations
   where id = (select max(id) from cb_chatbot_conversations where chatbot_id = l_bot_id);
   assert_true(dbms_lob.compare(l_text, l_long_text) = 0, 'Complete parsed assistant CLOB persisted');
   dbms_output.put_line('PASS context ordering, speaker attribution, recall, and long chat CLOBs');

   reset_bot;
   seed(12);
   update cb_chatbot_conversations set message = l_long_text where id = l_user_id;
   update cb_chatbots set current_summary = 'Prior summary|' where id = l_bot_id;
   cb_auto_summary_test_control.g_response_text := l_long_text;
   cb_agent.create_summary(l_model_id, l_bot_id, p_keep_latest_message_count => 0);
   l_request := json_object_t.parse(cb_auto_summary_test_control.g_summary_body);
   l_messages := l_request.get_array('messages');
   l_message := json_object_t(l_messages.get(1));
   l_text := l_message.get_clob('content');
   assert_true(dbms_lob.compare(l_text, l_long_text, dbms_lob.getlength(l_long_text),
      dbms_lob.instr(l_text, '[user] xxx') + 7, 1) = 0 and
      dbms_lob.instr(l_text, '<existing_running_summary>') > 0 and
      dbms_lob.instr(l_text, '[user]') > 0 and dbms_lob.instr(l_text, '[assistant]') > 0,
      'Summary sends full CLOB transcript, prior summary, and speaker labels');
   select current_summary into l_text from cb_chatbots where id = l_bot_id;
   assert_true(dbms_lob.compare(l_text, to_clob('Prior summary|') || l_long_text) = 0,
      'Summary appends complete raw CLOB with existing semantics');
   dbms_output.put_line('PASS long summary request and append');

   reset_bot;
   seed(2);
   update cb_chatbot_conversations set message = l_long_text
   where chatbot_id = l_bot_id and role = 'assistant';
   cb_agent.populate_latest_image_definition(l_bot_id);
   assert_true(cb_auto_summary_test_control.g_image_calls = 1
      and cb_auto_summary_test_control.g_image_model = 'fixture-image-model'
      and cb_auto_summary_test_control.g_image_tokens = 256
      and cb_auto_summary_test_control.g_last_url = 'http://fixture.invalid/image'
      and cb_auto_summary_test_control.g_authorization = 'Bearer fixture-image-key',
      'Image enrichment uses independent model, endpoint, tokens, and credential');
   l_request := json_object_t.parse(cb_auto_summary_test_control.g_image_body);
   l_messages := l_request.get_array('messages');
   l_message := json_object_t(l_messages.get(1));
   assert_true(dbms_lob.compare(l_message.get_clob('content'), l_long_text) = 0,
      'Image request includes complete assistant CLOB');
   select id, image_search_term into l_assistant_id, l_text from cb_chatbot_conversations
   where chatbot_id = l_bot_id and role = 'assistant';
   assert_true(dbms_lob.compare(l_text, to_clob(cb_auto_summary_test_control.gc_image_term)) = 0,
      'Image term stored');
   select count(*) into l_count from cb_chatbot_conversations
   where id = l_assistant_id and image_search_term_embedding is not null;
   assert_true(l_count = 1, 'Image term embedded');
   cb_agent.populate_latest_image_definition(l_bot_id);
   assert_true(cb_auto_summary_test_control.g_image_calls = 1, 'Complete image metadata is a no-op');
   update cb_chatbot_conversations set image_search_term = null,
      image_search_term_embedding = null where id = l_assistant_id;
   update cb_ai_models set max_tokens = null where id = l_image_model_id;
   cb_agent.populate_latest_image_definition(l_bot_id);
   assert_true(cb_auto_summary_test_control.g_image_tokens = 10000, 'Image fallback token limit');
   update cb_chatbot_conversations set image_search_term_embedding = null where id = l_assistant_id;
   l_http_calls := cb_auto_summary_test_control.g_http_calls;
   cb_agent.populate_latest_image_definition(l_bot_id);
   assert_true(cb_auto_summary_test_control.g_http_calls = l_http_calls,
      'Existing image term is embedded without another model call');
   dbms_output.put_line('PASS image model selection, full input, token fallback, and no-op paths');

   check_image_failure('IMAGE_ERROR');
   check_image_failure('RAW', to_clob('{"choices":[{"message":{"content":"   "}}]}'));
   check_image_failure('RAW', to_clob('not JSON'));
   check_image_failure('RAW', to_clob('{"choices":[]}'));
   reset_bot;
   seed(2);
   update cb_ai_models set signature_type = 'CLAUDE' where id = l_image_model_id;
   cb_agent.populate_latest_image_definition(l_bot_id);
   assert_true(cb_auto_summary_test_control.g_http_calls = 0,
      'Invalid image model rejected before HTTP');
   select count(*) into l_count from cb_logs where chatbot_id = l_bot_id;
   assert_true(l_count = 1, 'Invalid image configuration preserves logging behavior');
   reset_bot;
   cb_agent.populate_latest_image_definition(l_bot_id);
   assert_true(cb_auto_summary_test_control.g_http_calls = 0, 'No assistant image path is a no-op');
   dbms_output.put_line('PASS image failure behavior');

   reset_bot;
   seed(1);
   check_parse(null, 'No response received.');
   check_parse(to_clob('not JSON'), 'Error parsing JSON response:');
   check_parse(to_clob('{"choices":[]}'), 'Error: No choices found');
   check_parse(to_clob('{"choices":[{}]}'), 'Error: No message object');
   check_parse(to_clob('{"choices":[{"message":{}}]}'), 'Error: No assistant text');
   check_parse(to_clob('{"choices":[{"message":{"content":"  <think>hidden\nreason</think> Visible text  "}}]}'),
      'Visible text');
   dbms_output.put_line('PASS OpenAI response parsing and think-block/whitespace cleanup');

   rollback to cb_openai_fixture;
   select count(*) into l_count from cb_chatbots where id in (l_bot_id, l_other_bot_id);
   assert_true(l_count = 0, 'Fixture bots rolled back');
   select count(*) into l_count from cb_ai_models where id in (l_model_id, l_image_model_id);
   assert_true(l_count = 0, 'Fixture models rolled back');
   select count(*) into l_count from cb_chatbot_conversations where chatbot_id in (l_bot_id, l_other_bot_id);
   assert_true(l_count = 0, 'Fixture messages rolled back');
   select count(*) into l_count from cb_logs where chatbot_id = l_bot_id;
   assert_true(l_count = 0, 'Fixture logs rolled back');
   cb_auto_summary_test_control.reset;
   dbms_output.put_line('PASS all direct OpenAI scenarios (' || l_assertions || ' assertions); data rolled back.');
exception
   when others then
      rollback to cb_openai_fixture;
      cb_auto_summary_test_control.reset;
      raise;
end;
/
