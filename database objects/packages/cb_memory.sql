/**
 * @file cb_memory.sql
 * @description Conversation memory helpers for semantic recall of summarized messages.
 * @module cb_memory
 * @dependencies cb_chatbot_conversations, cb_logs, cb_agent_util, APEX_AI, APEX_DEBUG,
 *               DBMS_UTILITY
 * @notes Keeps embedding generation outside table triggers and outside the
 *        provider adapters. This package repairs summary degradation by
 *        recalling older summarized conversation messages when they are
 *        semantically relevant to the current turn.
 */
create or replace package cb_memory as
   gc_embedding_service_static_id constant varchar2(255) := 'db_onnx_model';

   /**
    * @function embed_message
    * @description Returns a vector embedding for nonblank message text.
    * @param p_message Complete CLOB message text; model limits are service-specific.
    * @param p_service_static_id APEX AI service static ID for the embedding model.
    * @param p_chatbot_id Optional chatbot ID for embedding-failure logs.
    * @returns VECTOR embedding, or null when p_message is null/blank or embedding fails.
    */
   function embed_message (
      p_message           in clob,
      p_service_static_id in varchar2 default gc_embedding_service_static_id,
      p_chatbot_id        in number default null
   ) return cb_chatbot_conversations.message_embedding%type;

   /**
    * @function get_recalled_messages
    * @description Returns summarized conversation messages relevant to the query embedding.
    * @param p_bot_id Chatbot identifier from cb_chatbots.
    * @param p_query_embedding Current user-message embedding.
    * @param p_max_messages Maximum matches before adding adjacent summarized messages. Default 5.
    * @returns CLOB containing a role/content JSON array in ID order, selected by
    *          semantic similarity, or null when no recalled messages exist.
    */
   function get_recalled_messages (
      p_bot_id          in number,
      p_query_embedding in vector,
      p_max_messages    in number default cb_agent_util.gc_recall_message_count
   ) return clob;

end cb_memory;
/
