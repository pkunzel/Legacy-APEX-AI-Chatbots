/**
 * @file cb_agent_util.sql
 * @description Shared JSON, context, validation, and OpenAI HTTP helpers.
 * @module cb_agent_util
 * @dependencies APEX_WEB_SERVICE, APEX_DEBUG, DBMS_LOB, DBMS_UTILITY,
 *               JSON_OBJECT_T, JSON_ARRAY_T
 * @notes Utility package for conversation, memory, and OpenAI calls. Not intended as an app-facing API.
 */
create or replace package cb_agent_util as

   /** @constant gc_recall_message_count
    * @description Default semantic match count before neighbor expansion for every recall entry point.
    */
   gc_recall_message_count constant pls_integer := 5;

   /**
    * @function format_error_message
    * @description Bounds diagnostic text to 2048 bytes without splitting characters.
    * @param p_message Complete diagnostic text; null remains null.
    * @returns VARCHAR2 containing the longest prefix fitting the exception limit.
    */
   function format_error_message(p_message in clob) return varchar2;

    /**
    * @procedure validate_provider_inputs
    * @description Validates common provider connection inputs.
    * @param p_url Provider endpoint URL.
    * @param p_api_key Provider credential or header value.
    * @param p_model Provider model identifier.
    */
   procedure validate_provider_inputs (
      p_url          in varchar2,
      p_api_key      in varchar2,
      p_model        in varchar2
   );

    /**
    * @function append_message
    * @description Appends a role/content JSON object to a message array.
    * @param p_messages JSON message array to extend.
    * @param p_role Conversation role for the appended message.
    * @param p_message Message content for the appended object.
    * @returns Resulting JSON array; the input array is not modified.
    */
   function append_message (
      p_messages in json_array_t,
      p_role     in varchar2,
      p_message  in clob
   ) return json_array_t;

    /**
    * @function append_array
    * @description Appends all objects from one JSON array to another.
    * @param p_target JSON array to extend.
    * @param p_source JSON array whose objects are appended.
    * @returns Resulting JSON array; the input array is not modified.
    */
   function append_array (
      p_target in json_array_t,
      p_source in json_array_t
   ) return json_array_t;

    /**
    * @function parse_message_array
    * @description Parses a JSON array CLOB, returning an empty array for null input.
    * @param p_messages JSON array text to parse.
    * @param p_context Context included in validation errors.
    * @param p_package_name Package name included in validation errors.
    * @returns Parsed JSON array, or an empty array when p_messages is null.
    */
   function parse_message_array (
      p_messages     in clob,
      p_context      in varchar2,
      p_package_name in varchar2
   ) return json_array_t;

   /**
    * @function build_system_context
    * @description Builds structured system context as one JSON object.
    * @param p_instructions Stable chatbot or task instructions.
    * @param p_global_context Optional chatbot-level stable context.
    * @param p_conversation_summary Optional running conversation summary.
    * @param p_retrieved_context Optional per-request retrieved memory.
    * @returns CLOB JSON object containing named system-context sections.
    */
   function build_system_context (
      p_instructions         in clob,
      p_global_context       in clob default null,
      p_conversation_summary in clob default null,
      p_retrieved_context    in clob default null
   ) return clob;

   /**
    * @function flatten_system_context
    * @description Formats structured system context as one labeled text prompt.
    * @param p_system_context Structured system-context JSON.
    * @returns CLOB containing populated sections in their defined order.
    */
   function flatten_system_context (
      p_system_context in clob
   ) return clob;

    /**
    * @function make_api_request
    * @description Sends an OpenAI JSON POST with Content-Type and Authorization headers.
    * @param p_url Provider endpoint URL.
    * @param p_api_key Provider credential/header value.
    * @param p_clob_request JSON request payload.
    * @returns CLOB containing the HTTP response body or provider error diagnostics.
    */
   function make_api_request (
      p_url          in varchar2,
      p_api_key      in varchar2,
      p_clob_request in clob
   ) return clob;

end cb_agent_util;
/
