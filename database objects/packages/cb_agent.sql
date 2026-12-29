/**
 * @file cb_agent.sql
 * @description Public model-ID API for OpenAI chatbot replies, summaries, and image metadata.
 * @module cb_agent
 * @dependencies cb_ai_models, cb_chatbots, cb_chatbot_conversations, cb_logs,
 *               APEX_DEBUG, cb_agent_util, cb_memory, cb_adapter_openai
 * @notes SIGNATURE_TYPE accepts OPENAI, OPENAI_COMPATIBLE, or OPENAI_COMPAT.
 *        Caller-owned transactions. Audit external callers before replacing this API.
 */
create or replace package cb_agent as
   -- Retained OpenAI signature aliases.
   gc_signature_openai            constant varchar2(30) := 'OPENAI';
   gc_signature_openai_compatible constant varchar2(30) := 'OPENAI_COMPATIBLE';

   /**
    * @function extract_message_metadata
    * @description Resolve explicit references in a new message using same-bot context.
    * @param p_model_id Chat model configuration.
    * @param p_bot_id Chatbot owning the conversation.
    * @param p_role Speaker of the new message.
    * @param p_message Original message text.
    * @returns Flat JSON object or null for absent or unavailable references.
    */
   function extract_message_metadata (
      p_model_id in number,
      p_bot_id   in number,
      p_role     in varchar2,
      p_message  in clob
   ) return clob;

   -- Fallback when neither the caller nor the model supplies a token limit.
   gc_openai_max_tokens constant number := 10000;

   /**
    * @function get_text_response
    * @description Loads cb_ai_models and generates a reply through CB_ADAPTER_OPENAI.
    * @param p_model_id AI model configuration ID from cb_ai_models.
    * @param p_bot_id Chatbot identifier from cb_chatbots.
    * @param p_current_message_id Current saved user-message row from cb_chatbot_conversations.
    * @param p_recall_message_count Number of older summarized messages to recall through conversation memory. Default: 5 matches before adding neighbors.
    * @param p_max_tokens Optional maximum response tokens. Overrides cb_ai_models.max_tokens; otherwise that value or 10000 is used.
    * @returns CLOB containing assistant text or provider response parse diagnostics.
    *          Complete message text remains CLOB throughout.
    */
   function get_text_response (
      p_model_id             in number,
      p_bot_id               in number,
      p_current_message_id   in number,
      p_recall_message_count in number default cb_agent_util.gc_recall_message_count,
      p_max_tokens           in number default null
   ) return clob;

   /**
    * @procedure populate_latest_image_definition
    * @description Uses the chatbot image-definition prompt and configured image
    *              model to enrich the latest assistant message with an
    *              image-search term and its embedding. Calls that find no
    *              assistant message or an already-enriched message do nothing.
    * @param p_bot_id Chatbot identifier from cb_chatbots.
    */
   procedure populate_latest_image_definition (
      p_bot_id in cb_chatbots.id%type
   );

   /**
    * @procedure create_summary
    * @description Loads cb_ai_models, summarizes older
    *              conversation rows, appends the raw model summary, and marks
    *              summarized rows as summarized.
    * @param p_model_id AI model configuration ID from cb_ai_models.
    * @param p_bot_id Chatbot identifier from cb_chatbots.
    * @param p_keep_latest_message_count Number of latest unsummarized rows to keep live.
    * @param p_max_tokens Optional maximum response tokens. Overrides cb_ai_models.max_tokens; otherwise that value or 10000 is used.
    */
   procedure create_summary (
      p_model_id                   in number,
      p_bot_id                     in number,
      p_keep_latest_message_count  in number default 10,
      p_max_tokens                 in number default null
   );

end cb_agent;
/
