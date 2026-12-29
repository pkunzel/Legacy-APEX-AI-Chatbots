/**
 * @file cb_conversation.sql
 * @description Conversation lifecycle API for submitting chat turns, archiving,
 *              or clearing a chatbot's live transcript.
 * @module cb_conversation
 * @dependencies cb_agent, cb_agent_util, cb_chatbots, cb_chatbot_conversations,
 *               cb_chatbot_archives, cb_chatbot_images, cb_logs,
 *               APEX_DEBUG
 * @notes The package does not commit. Automatic summarization rolls back only
 *        its own work to a private savepoint; the APEX caller owns the transaction.
 */
create or replace package cb_conversation as

   /**
    * @procedure submit_turn
    * @description Submits a new user message and stores its assistant response.
    *              When p_user_message is null or blank, appends another
    *              response for the latest live user message.
    *              After saving the reply, automatically summarizes at 30 or more
    *              unsummarized rows, keeping the newest 12. Uses the current model
    *              and its configured summary token limit. Threshold turns wait
    *              for an extra model call. Summary failures are logged, preserve
    *              the completed turn, and are retried after the next successful turn.
    * @param p_model_id AI model configuration ID from cb_ai_models.
    * @param p_chatbot_id Chatbot identifier from cb_chatbots.
    * @param p_user_message Complete CLOB user message, or null/blank to regenerate.
    * @param p_recall_message_count Number of summarized messages to recall. Default: 5 matches before adding neighbors.
    * @param p_max_tokens Optional provider response token limit.
    */
   procedure submit_turn (
      p_model_id             in cb_ai_models.id%type,
      p_chatbot_id           in cb_chatbots.id%type,
      p_user_message         in cb_chatbot_conversations.message%type default null,
      p_recall_message_count in number default cb_agent_util.gc_recall_message_count,
      p_max_tokens           in number default null
   );

   /**
    * @function get_current_image_blob
    * @description Returns the chatbot image whose definition is semantically
    *              closest to the latest assistant image-search term.
    * @param p_chatbot_id Chatbot identifier from cb_chatbots.
    * @returns Selected image BLOB, or null when no eligible image exists or lookup fails.
    */
   function get_current_image_blob (
      p_chatbot_id in cb_chatbots.id%type
   ) return cb_chatbots.image%type;

   /**
    * @procedure archive_chat
    * @description Saves the complete live conversation, chatbot metadata,
    *              running summary, and summary prompt as one archive row.
    *              It does not change live messages or the running summary.
    * @param p_id_chat_bot Chatbot identifier from cb_chatbots.
    */
   procedure archive_chat (
      p_id_chat_bot in number
   );

   /**
    * @procedure clear_conversation
    * @description Removes live conversation messages and clears the chatbot's
    *              running summary without creating an archive row.
    * @param p_chatbot_id Chatbot identifier from cb_chatbots.
    */
   procedure clear_conversation (
      p_chatbot_id in number
   );

end cb_conversation;
/
