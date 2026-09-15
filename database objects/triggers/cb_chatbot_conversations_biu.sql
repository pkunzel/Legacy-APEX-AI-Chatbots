/**
 * @file cb_chatbot_conversations_biu.sql
 * @description Defines cb_chatbot_conversations_biu for the chatbot POC.
 * @module cb_chatbot_conversations_biu
 * @dependencies cb_memory, cb_chatbot_conversations
 * @notes Runs in the caller transaction. CLOB cannot appear in UPDATE OF;
 *        the UPDATING predicate preserves message-only embedding updates.
 */
create or replace trigger cb_chatbot_conversations_biu
before insert or update
on cb_chatbot_conversations
for each row
begin
   if inserting or updating('MESSAGE') then
      if :new.message is not null then
         :new.message_embedding := cb_memory.embed_message(
            p_message    => :new.message,
            p_chatbot_id => :new.chatbot_id
         );
      else
         :new.message_embedding := null;
      end if;
   end if;
end;
/
