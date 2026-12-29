/**
 * @file cb_chatbot_conversations_biu.sql
 * @description Defines cb_chatbot_conversations_biu for the chatbot POC.
 * @module cb_chatbot_conversations_biu
 * @dependencies cb_memory, cb_chatbot_conversations
 * @notes Runs in the caller transaction. CLOB cannot appear in UPDATE OF;
 *        only text and metadata changes refresh the vector.
 */
create or replace trigger cb_chatbot_conversations_biu
before insert or update
on cb_chatbot_conversations
for each row
begin
   if updating('MESSAGE') and not updating('MESSAGE_METADATA') then
      :new.message_metadata := null;
   end if;

   if inserting or updating('MESSAGE') or updating('MESSAGE_METADATA') then
      if :new.message is not null then
         :new.message_embedding := cb_memory.embed_message(
            p_message    => :new.message || case when :new.message_metadata is not null
                                              then chr(10) || :new.message_metadata end,
            p_chatbot_id => :new.chatbot_id
         );
      else
         :new.message_embedding := null;
      end if;
   end if;
end;
/
