/**
 * @file auto-summary-validation.sql
 * @description Exercises real conversation, summary, adapters, memory, and triggers
 *              with controlled boundaries and rollback-based data fixtures.
 * @module auto_summary_validation
 * @dependencies install-auto-summary-fixture.sql in CB_AUTO_SUMMARY_TEST
 * @notes No DDL, commits, external HTTP, or production credentials. Data is
 *        rolled back on success or failure; session-local counters are not transactional.
 */
set define off
set serveroutput on
set sqlblanklines on
whenever sqlerror exit failure rollback

declare
   l_invalid_count number;
begin
   if sys_context('USERENV', 'SESSION_USER') <> 'CB_AUTO_SUMMARY_TEST'
   or sys_context('USERENV', 'CURRENT_SCHEMA') <> 'CB_AUTO_SUMMARY_TEST' then
      raise_application_error(-20001, 'Validation requires the disposable CB_AUTO_SUMMARY_TEST owner.');
   end if;
   select count(*) into l_invalid_count from user_objects where status <> 'VALID';
   if l_invalid_count <> 0 then
      raise_application_error(-20001, 'Compile fixture objects and inspect USER_ERRORS first.');
   end if;
end;
/

declare
   l_model_id cb_ai_models.id%type;
   l_other_model_id cb_ai_models.id%type;
   l_bot_id cb_chatbots.id%type;
   l_other_bot_id cb_chatbots.id%type;
   l_original_id cb_chatbot_conversations.id%type;
   l_original_text clob;
   l_original_embedding cb_chatbot_conversations.message_embedding%type;
   l_text clob;
   l_distance number;
   l_count number;
   l_recall clob;
   l_recalled_array json_array_t;
   l_chat_error_seen boolean := false;
   l_assertions pls_integer := 0;
   l_embedding_count number;
   gc_initial_summary constant varchar2(100) := 'Prior summary|';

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
      update cb_chatbots
      set current_summary = gc_initial_summary,
          summary_prompt = cb_auto_summary_test_control.gc_summary_prompt
      where id = l_bot_id;
      update cb_ai_models set signature_type = 'OPENAI', model = 'fixture-chat-model'
      where id = l_model_id;
   end;

   procedure seed_messages(p_count in pls_integer, p_bot_id in number) is
   begin
      for i in 1 .. p_count loop
         insert into cb_chatbot_conversations(chatbot_id, role, message)
         values(p_bot_id, case when mod(i, 2) = 1 then 'user' else 'assistant' end,
                'Seed message ' || i);
      end loop;
   end;

   procedure submit(p_message in clob default 'Controlled user question') is
   begin
      cb_conversation.submit_turn(
         p_model_id => l_model_id,
         p_chatbot_id => l_bot_id,
         p_user_message => p_message,
         p_max_tokens => 77
      );
   end;

   procedure assert_state(p_total in number, p_live in number, p_summary in varchar2) is
      l_total number;
      l_live number;
      l_summary clob;
   begin
      select count(*), nvl(sum(case when is_summarized = 'N' then 1 else 0 end), 0)
      into l_total, l_live from cb_chatbot_conversations where chatbot_id = l_bot_id;
      assert_true(l_total = p_total, 'Original message row count remains ' || p_total);
      assert_true(l_live = p_live, 'Unsummarized row count is ' || p_live);
      select current_summary into l_summary from cb_chatbots where id = l_bot_id;
      assert_true(dbms_lob.compare(l_summary, to_clob(p_summary)) = 0, 'Running summary content');
   end;

   procedure assert_latest_twelve is
      l_wrong_flags number;
   begin
      select count(*) into l_wrong_flags
      from (
         select is_summarized, summarized_date, row_number() over(order by id desc) rn
         from cb_chatbot_conversations where chatbot_id = l_bot_id
      )
      where (rn <= 12 and (is_summarized <> 'N' or summarized_date is not null))
         or (rn > 12 and (is_summarized <> 'Y' or summarized_date is null));
      assert_true(l_wrong_flags = 0, 'Newest 12 IDs remain live; older rows are marked and dated');
   end;

   procedure assert_logs(p_expected in number) is
      l_log_count number;
   begin
      select count(*) into l_log_count from cb_logs
      where chatbot_id = l_bot_id and location = 'cb_conversation.summarize_if_needed';
      assert_true(l_log_count = p_expected, 'Automatic-summary log count is ' || p_expected);
   end;

   procedure assert_reply is
      l_role cb_chatbot_conversations.role%type;
      l_reply clob;
   begin
      select role, message into l_role, l_reply from cb_chatbot_conversations
      where id = (select max(id) from cb_chatbot_conversations where chatbot_id = l_bot_id);
      assert_true(l_role = 'assistant' and
         dbms_lob.compare(l_reply, to_clob(cb_auto_summary_test_control.gc_reply)) = 0,
         'Completed assistant reply remains stored');
   end;
begin
   savepoint cb_auto_summary_fixture;
   insert into cb_ai_models(name, signature_type, url, api_key, model, max_tokens)
   values('Auto summary fixture model', 'OPENAI', 'http://fixture.invalid/chat',
          'fixture-not-a-secret', 'fixture-chat-model', 512)
   returning id into l_model_id;
   insert into cb_ai_models(name, signature_type, url, api_key, model, max_tokens)
   values('Other fixture model', 'OPENAI', 'http://fixture.invalid/chat',
          'fixture-not-a-secret', 'fixture-other-model', 256)
   returning id into l_other_model_id;
   insert into cb_chatbots(name, image_llm_model_id, prompt, summary_prompt, current_summary)
   values('Auto summary fixture bot', l_other_model_id, 'Controlled chat instructions',
          cb_auto_summary_test_control.gc_summary_prompt, gc_initial_summary)
   returning id into l_bot_id;
   insert into cb_chatbots(name, image_llm_model_id, prompt, summary_prompt, current_summary)
   values('Untouched fixture bot', l_other_model_id, 'Other chat instructions',
          cb_auto_summary_test_control.gc_summary_prompt, 'Other summary|')
   returning id into l_other_bot_id;
   seed_messages(31, l_other_bot_id);

   reset_bot;
   seed_messages(27, l_bot_id);
   submit;
   assert_state(29, 29, gc_initial_summary);
   assert_true(cb_auto_summary_test_control.g_chat_calls = 1 and
      cb_auto_summary_test_control.g_summary_calls = 0, 'No summary below threshold');
   assert_logs(0);
   dbms_output.put_line('PASS below threshold');

   reset_bot;
   seed_messages(28, l_bot_id);
   select min(id) into l_original_id from cb_chatbot_conversations where chatbot_id = l_bot_id;
   l_original_text := to_clob(rpad('a', 20000, 'a')) || rpad('b', 20000, 'b');
   update cb_chatbot_conversations set message = l_original_text where id = l_original_id;
   select message_embedding into l_original_embedding from cb_chatbot_conversations
   where id = l_original_id;
   l_embedding_count := cb_auto_summary_test_control.g_embedding_calls;
   submit;
   assert_state(30, 12, gc_initial_summary || cb_auto_summary_test_control.gc_summary);
   assert_latest_twelve;
   assert_reply;
   assert_true(cb_auto_summary_test_control.g_summary_calls = 1, 'Exactly one summary at 30');
   assert_true(cb_auto_summary_test_control.g_chat_tokens = 77 and
      cb_auto_summary_test_control.g_summary_tokens = 512, 'Summary uses model token default');
   assert_true(cb_auto_summary_test_control.g_chat_model = 'fixture-chat-model' and
      cb_auto_summary_test_control.g_summary_model = 'fixture-chat-model',
      'Summary reuses current chat model, not image or other model');
   select message, vector_distance(message_embedding, l_original_embedding, euclidean)
   into l_text, l_distance from cb_chatbot_conversations where id = l_original_id;
   assert_true(dbms_lob.compare(l_text, l_original_text) = 0 and l_distance = 0,
      'Original long text and embedding remain intact');
   assert_true(cb_auto_summary_test_control.g_embedding_calls = l_embedding_count + 2,
      'Summary flag updates do not regenerate embeddings');
   l_recall := cb_memory.get_recalled_messages(l_bot_id, l_original_embedding);
   l_recalled_array := json_array_t.parse(l_recall);
   assert_true(l_recalled_array.get_size = 14, 'Summarized original rows remain recallable');
   select count(*) into l_count from cb_chatbot_conversations
   where chatbot_id = l_other_bot_id and is_summarized = 'N';
   assert_true(l_count = 31, 'Another chatbot above threshold is untouched');
   select current_summary into l_text from cb_chatbots where id = l_other_bot_id;
   assert_true(dbms_lob.compare(l_text, to_clob('Other summary|')) = 0, 'Other summary untouched');
   assert_logs(0);
   dbms_output.put_line('PASS threshold, isolation, model/token defaults, persistence, recall');

   reset_bot;
   seed_messages(35, l_bot_id);
   submit;
   assert_state(37, 12, gc_initial_summary || cb_auto_summary_test_control.gc_summary);
   assert_latest_twelve;
   assert_true(cb_auto_summary_test_control.g_summary_calls = 1, 'Backlog triggers once');
   dbms_output.put_line('PASS above threshold');

   reset_bot;
   seed_messages(28, l_bot_id);
   submit;
   for i in 1 .. 8 loop
      submit;
   end loop;
   assert_state(46, 28, gc_initial_summary || cb_auto_summary_test_control.gc_summary);
   assert_true(cb_auto_summary_test_control.g_summary_calls = 1, 'No second summary before 30');
   submit;
   assert_state(48, 12, gc_initial_summary || cb_auto_summary_test_control.gc_summary
      || cb_auto_summary_test_control.gc_summary);
   assert_latest_twelve;
   assert_true(cb_auto_summary_test_control.g_summary_calls = 2, 'Nine turns trigger another summary');
   dbms_output.put_line('PASS repeat cycle');

   reset_bot;
   seed_messages(47, l_bot_id);
   update cb_chatbot_conversations set is_summarized = 'Y', summarized_date = sysdate
   where id in (select id from cb_chatbot_conversations where chatbot_id = l_bot_id
                order by id fetch first 20 rows only);
   submit;
   assert_state(49, 29, gc_initial_summary);
   assert_true(cb_auto_summary_test_control.g_summary_calls = 0, 'Historical Y rows do not count');
   dbms_output.put_line('PASS unsummarized-only count');

   reset_bot;
   seed_messages(29, l_bot_id);
   submit(to_clob(chr(9) || ' '));
   assert_state(30, 12, gc_initial_summary || cb_auto_summary_test_control.gc_summary);
   assert_latest_twelve;
   assert_true(cb_auto_summary_test_control.g_chat_calls = 1 and
      cb_auto_summary_test_control.g_summary_calls = 1, 'Regeneration reaches threshold');
   dbms_output.put_line('PASS regeneration');

   reset_bot;
   seed_messages(30, l_bot_id);
   assert_state(30, 30, gc_initial_summary);
   assert_true(cb_auto_summary_test_control.g_summary_calls = 0, 'Direct inserts do not summarize');
   submit(null);
   assert_state(31, 12, gc_initial_summary || cb_auto_summary_test_control.gc_summary);
   assert_latest_twelve;
   dbms_output.put_line('PASS direct DML followed by automatic catch-up');

   reset_bot;
   seed_messages(28, l_bot_id);
   update cb_chatbots set summary_prompt = ' ' where id = l_bot_id;
   submit;
   assert_state(30, 30, gc_initial_summary);
   assert_reply;
   assert_logs(1);
   assert_true(cb_auto_summary_test_control.g_summary_calls = 0, 'Missing prompt avoids provider call');
   select error into l_text from cb_logs
   where chatbot_id = l_bot_id and location = 'cb_conversation.summarize_if_needed';
   assert_true(dbms_lob.instr(l_text, 'Create a summary prompt') > 0, 'Missing prompt error retained');
   update cb_chatbots set summary_prompt = cb_auto_summary_test_control.gc_summary_prompt
   where id = l_bot_id;
   submit;
   assert_state(32, 12, gc_initial_summary || cb_auto_summary_test_control.gc_summary);
   assert_latest_twelve;
   assert_logs(1);
   dbms_output.put_line('PASS missing prompt and retry');

   reset_bot;
   seed_messages(28, l_bot_id);
   cb_auto_summary_test_control.g_mode := 'PROVIDER_ERROR';
   submit;
   assert_state(30, 30, gc_initial_summary);
   assert_reply;
   assert_logs(1);
   select error into l_text from cb_logs
   where chatbot_id = l_bot_id and location = 'cb_conversation.summarize_if_needed';
   assert_true(dbms_lob.instr(l_text, 'status 500') > 0, 'Provider error stack captured');
   cb_auto_summary_test_control.g_mode := 'SUCCESS';
   submit;
   assert_state(32, 12, gc_initial_summary || cb_auto_summary_test_control.gc_summary);
   assert_latest_twelve;
   assert_true(cb_auto_summary_test_control.g_summary_calls = 2, 'Failed provider call is retried');
   dbms_output.put_line('PASS provider failure and retry');

   reset_bot;
   seed_messages(28, l_bot_id);
   cb_auto_summary_test_control.g_mode := 'PARTIAL_WRITE';
   submit;
   assert_true(cb_auto_summary_test_control.g_partial_write_seen, 'Fault occurred after real summary write');
   assert_state(30, 30, gc_initial_summary);
   assert_reply;
   assert_logs(1);
   select count(*) into l_count from cb_chatbot_conversations
   where chatbot_id = l_bot_id and summarized_date is not null;
   assert_true(l_count = 0, 'Failure restores summary flags and dates');
   dbms_output.put_line('PASS rollback of partial summary changes');

   reset_bot;
   seed_messages(28, l_bot_id);
   cb_auto_summary_test_control.g_mode := 'PROVIDER_ERROR';
   cb_auto_summary_test_control.g_fail_logs := true;
   cb_auto_summary_test_control.g_fail_debug := true;
   submit;
   assert_state(30, 30, gc_initial_summary);
   assert_reply;
   assert_logs(0);
   assert_true(cb_auto_summary_test_control.g_debug_errors > 0, 'Debug logging was attempted');
   dbms_output.put_line('PASS database and debug logging failures');

   reset_bot;
   seed_messages(28, l_bot_id);
   savepoint cb_caller_before_turn;
   submit;
   assert_state(30, 12, gc_initial_summary || cb_auto_summary_test_control.gc_summary);
   rollback to cb_caller_before_turn;
   assert_state(28, 28, gc_initial_summary);
   assert_logs(0);
   dbms_output.put_line('PASS caller rollback after successful summary');

   reset_bot;
   seed_messages(28, l_bot_id);
   savepoint cb_caller_before_turn;
   cb_auto_summary_test_control.g_mode := 'PROVIDER_ERROR';
   submit;
   assert_state(30, 30, gc_initial_summary);
   assert_logs(1);
   rollback to cb_caller_before_turn;
   assert_state(28, 28, gc_initial_summary);
   assert_logs(0);
   dbms_output.put_line('PASS caller rollback also removes failure log');

   reset_bot;
   seed_messages(28, l_bot_id);
   savepoint cb_caller_before_turn;
   cb_auto_summary_test_control.g_mode := 'CHAT_ERROR';
   begin
      submit;
   exception
      when others then
         l_chat_error_seen := true;
   end;
   assert_true(l_chat_error_seen, 'Chat provider failures still propagate');
   assert_true(cb_auto_summary_test_control.g_summary_calls = 0, 'Failed chat never summarizes');
   rollback to cb_caller_before_turn;
   assert_state(28, 28, gc_initial_summary);
   dbms_output.put_line('PASS failed chat does not trigger summary');

   reset_bot;
   seed_messages(30, l_bot_id);
   cb_agent.create_summary(p_model_id => l_model_id, p_bot_id => l_bot_id);
   assert_state(30, 10, gc_initial_summary || cb_auto_summary_test_control.gc_summary);
   assert_true(cb_auto_summary_test_control.g_chat_calls = 0 and
      cb_auto_summary_test_control.g_summary_calls = 1, 'Manual call keeps its default of 10');
   dbms_output.put_line('PASS manual default compatibility');

   reset_bot;
   update cb_ai_models set signature_type = 'ANTHROPIC', model = 'fixture-claude-model'
   where id = l_model_id;
   seed_messages(28, l_bot_id);
   submit;
   assert_state(30, 12, gc_initial_summary || cb_auto_summary_test_control.gc_summary);
   assert_latest_twelve;
   assert_true(cb_auto_summary_test_control.g_summary_model = 'fixture-claude-model' and
      cb_auto_summary_test_control.g_summary_tokens = 512, 'Claude uses current model and default tokens');
   dbms_output.put_line('PASS Claude adapter');

   rollback to cb_auto_summary_fixture;
   select count(*) into l_count from cb_chatbots where id in (l_bot_id, l_other_bot_id);
   assert_true(l_count = 0, 'Fixture chatbot rows rolled back');
   select count(*) into l_count from cb_ai_models where id in (l_model_id, l_other_model_id);
   assert_true(l_count = 0, 'Fixture model rows rolled back');
   select count(*) into l_count from cb_chatbot_conversations where chatbot_id in (l_bot_id, l_other_bot_id);
   assert_true(l_count = 0, 'Fixture conversation rows rolled back');
   select count(*) into l_count from cb_logs where chatbot_id in (l_bot_id, l_other_bot_id);
   assert_true(l_count = 0, 'Fixture logs rolled back');
   cb_auto_summary_test_control.reset;
   dbms_output.put_line('PASS all automatic-summary scenarios (' || l_assertions || ' assertions); fixture data rolled back.');
exception
   when others then
      rollback to cb_auto_summary_fixture;
      cb_auto_summary_test_control.reset;
      raise;
end;
/
