/**
 * @file cb_memory.plb
 * @description Conversation memory package body for semantic recall of summarized messages.
 * @module cb_memory
 * @dependencies cb_chatbot_conversations, cb_logs, cb_agent_util, APEX_AI, APEX_DEBUG,
 *               DBMS_UTILITY
 * @notes Embedding failures are logged and returned as null so callers can
 *        continue without semantic recall.
 */
create or replace package body cb_memory as

   /**
    * @procedure log_embedding_error
    * @description Writes embedding failures to the POC log table without blocking callers.
    */
   procedure log_embedding_error (
      p_chatbot_id in number,
      p_location   in varchar2
   ) is
   begin
      insert into cb_logs (
         chatbot_id,
         error,
         location
      ) values (
         p_chatbot_id,
         dbms_utility.format_error_stack
         || dbms_utility.format_error_backtrace,
         p_location
      );
   exception
      when others then
         apex_debug.error(
            'Unexpected error while logging embedding failure: '
            || dbms_utility.format_error_stack
         );
   end log_embedding_error;

   /**
    * @function get_embedding_text
    * @description Normalizes message text accepted by APEX_AI.
    */
   function get_embedding_text (
      p_message in clob
   ) return clob is
      l_message clob;
   begin
      if p_message is null then
         return null;
      end if;

      l_message := p_message;

      if not regexp_like(l_message, '[^[:space:]]') then
         return null;
      end if;

      return l_message;
   end get_embedding_text;

   /**
    * @function embed_message
    * @description Generates an embedding using the configured APEX AI service.
    */
   function embed_message (
      p_message           in clob,
      p_service_static_id in varchar2 default gc_embedding_service_static_id,
      p_chatbot_id        in number default null
   ) return cb_chatbot_conversations.message_embedding%type is
      l_message   clob;
      l_embedding cb_chatbot_conversations.message_embedding%type;
   begin
      if p_service_static_id is null then
         raise_application_error(-20001, 'Embedding service static ID cannot be null');
      end if;

      l_message := get_embedding_text(p_message);

      if l_message is null then
         return null;
      end if;

      l_embedding := apex_ai.get_vector_embeddings(
         p_value             => l_message,
         p_service_static_id => p_service_static_id
      );

      return l_embedding;
   exception
      when others then
         apex_debug.error(
            'Unexpected error in cb_memory.embed_message: '
            || dbms_utility.format_error_stack
         );

         log_embedding_error(
            p_chatbot_id => p_chatbot_id,
            p_location   => 'cb_memory.embed_message.apex_ai.get_vector_embeddings'
         );

         return null;
   end embed_message;

   /**
    * @function get_recalled_messages
    * @description Selects relevant summarized messages by similarity, adds immediate neighbors and returns
    *              role/content JSON in ID order, preserving speaker attribution.
    */
   function get_recalled_messages (
      p_bot_id          in number,
      p_query_embedding in vector,
      p_max_messages    in number default cb_agent_util.gc_recall_message_count
   ) return clob is
      l_messages json_array_t := json_array_t();
   begin
      if p_bot_id is null then
         raise_application_error(-20001, 'Chatbot ID cannot be null');
      elsif p_query_embedding is null then
         return null;
      elsif nvl(p_max_messages, 0) <= 0 then
         return null;
      end if;

      for rec in (
         with history as (
            select id, is_summarized, message_embedding,
                   lag(id) over (order by id) prev_id,
                   lead(id) over (order by id) next_id
              from cb_chatbot_conversations
             where chatbot_id = p_bot_id
         ), hits as (
            select id, prev_id, next_id
              from history
             where is_summarized = 'Y'
               and message_embedding is not null
             order by vector_distance(message_embedding, p_query_embedding, cosine), id desc
             fetch first p_max_messages rows only
         )
         select c.role, c.message
           from cb_chatbot_conversations c
          where c.chatbot_id = p_bot_id
            and c.is_summarized = 'Y'
            and exists (
               select 1 from hits h
                where c.id in (h.prev_id, h.id, h.next_id)
            )
          order by c.id
      )
      loop
         l_messages := cb_agent_util.append_message(
            p_messages => l_messages,
            p_role     => rec.role,
            p_message  => rec.message
         );
      end loop;

      if l_messages.get_size() = 0 then
         return null;
      end if;

      return l_messages.to_clob();
   exception
      when others then
         apex_debug.error(
            'Unexpected error in cb_memory.get_recalled_messages: '
            || dbms_utility.format_error_stack
         );
         raise;
   end get_recalled_messages;

end cb_memory;
/
