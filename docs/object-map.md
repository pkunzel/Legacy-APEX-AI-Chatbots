# Object Map

## Tables

| Object | File | Purpose |
| --- | --- | --- |
| `CB_CONFIG` | `tables/cb_config.sql` | Application-wide image visibility and default-avatar configuration. |
| `CB_CHATBOTS` | `tables/cb_chatbots.sql` | Stores chatbot definitions, display image metadata, prompts, welcome text, global context, summary prompt, current summary, and created date. |
| `CB_CHATBOT_IMAGES` | `tables/cb_chatbot_images.sql` | Stores chatbot-owned images, text definitions, definition embeddings, thumbnail flags, and searchable product context. |
| `CB_AI_MODELS` | `tables/cb_ai_models.sql` | Stores AI model connection configurations, including signature type, endpoint URL, raw API secret, provider model ID, and optional token limit. |
| `CB_CHATBOT_CONVERSATIONS` | `tables/cb_chatbot_conversations.sql` | Stores chatbot conversation messages, message role, CLOB message text, optional `vector(384, float32)` message embedding, summary status, and created date. |
| `CB_CHATBOT_ARCHIVES` | `tables/cb_chatbot_archives.sql` | Stores one complete archived conversation per row as a JSON transcript, with chatbot ID, name, system-prompt, running-summary, and summary-prompt snapshots. |
| `CB_LOGS` | `tables/cb_logs.sql` | Lightweight dump table for non-blocking proof-of-concept errors, including embedding, image-enrichment, and image-selection failures. |

## Package Specs

| Object | File | Purpose |
| --- | --- | --- |
| `CB_AGENT` | `packages/cb_agent.sql` | Public facade API for getting provider-backed text responses and creating conversation summaries. |
| `CB_AGENT_UTIL` | `packages/cb_agent_util.sql` | Shared validation, structured system-context JSON, message helpers, and HTTP request helper. |
| `CB_ADAPTER_OPENAI` | `packages/cb_adapter_openai.sql` | OpenAI-compatible payload, request, and response parsing API. |
| `CB_ADAPTER_CLAUDE` | `packages/cb_adapter_claude.sql` | Anthropic/Claude-compatible payload, request, and response parsing API. |
| `CB_MEMORY` | `packages/cb_memory.sql` | Conversation memory helper API using the APEX AI service static ID `db_onnx_model` to embed messages, log embedding failures, and recall summarized messages. |
| `CB_CONVERSATION` | `packages/cb_conversation.sql` | Conversation lifecycle API for submitting or regenerating a chat turn, retrieving an image for the newest available assistant image-search term, archiving a live transcript, or clearing it without an archive. |

## Package Bodies

| Object | File | Purpose |
| --- | --- | --- |
| `CB_AGENT` | `package bodies/cb_agent.plb` | Loads optional AI model configuration, normalizes provider signatures, fetches prompt/history, creates provider subtype, dispatches chat requests, and owns summary creation updates. |
| `CB_AGENT_UTIL` | `package bodies/cb_agent_util.plb` | Implements structured system-context JSON construction/parsing/flattening, message handling, and HTTP POST behavior. |
| `CB_ADAPTER_OPENAI` | `package bodies/cb_adapter_openai.plb` | Flattens system context, builds OpenAI-compatible chat-completion payloads, and extracts assistant text. |
| `CB_ADAPTER_CLAUDE` | `package bodies/cb_adapter_claude.plb` | Builds Anthropic system blocks with stable-prefix/summary cache breakpoints, logs cache usage, and extracts assistant text. |
| `CB_MEMORY` | `package bodies/cb_memory.plb` | Calls `APEX_AI.GET_VECTOR_EMBEDDINGS` for nonblank message text, logs embedding failures to `CB_LOGS`, and recalls relevant summarized messages. |
| `CB_CONVERSATION` | `package bodies/cb_conversation.plb` | Persists complete chat turns or replacement replies, returns the closest chatbot image for the newest available assistant image-search-term embedding, or null, creates archive snapshots without changing live data, and separately clears live conversation rows and resets the running summary. |

## Triggers

| Object | File | Purpose |
| --- | --- | --- |
| `CB_CHATBOT_CONVERSATIONS_BIU` | `triggers/cb_chatbot_conversations_biu.sql` | Populates `MESSAGE_EMBEDDING` before insert or message update. |
| `CB_CHATBOT_IMAGES_BIU` | `triggers/cb_chatbot_images_biu.sql` | Populates `IMAGE_DEFINITION_EMBEDDING` before insert or image definition update. |

## Type Specs

`CB_MEMORY`'s package body depends on `CB_AGENT_UTIL.append_message` to build
recalled role/content JSON. Install the `CB_AGENT_UTIL` specification before
compiling the `CB_MEMORY` body, and ensure its body is valid before recall runs.

| Object | File | Purpose |
| --- | --- | --- |
| `CB_PROVIDER_T` | `types/cb_provider_t.sql` | Abstract provider contract with URL, API key, model, max tokens, and polymorphic text response methods. |
| `CB_OPENAI_PROVIDER_T` | `types/cb_openai_provider_t.sql` | Final subtype for OpenAI-compatible calls. |
| `CB_CLAUDE_PROVIDER_T` | `types/cb_claude_provider_t.sql` | Final subtype for Anthropic/Claude calls. |

## Type Bodies

| Object | File | Purpose |
| --- | --- | --- |
| `CB_OPENAI_PROVIDER_T` | `type bodies/cb_openai_provider_t.plb` | Implements OpenAI provider identity and delegates text response work to `CB_ADAPTER_OPENAI`. |
| `CB_CLAUDE_PROVIDER_T` | `type bodies/cb_claude_provider_t.plb` | Implements Claude provider identity and delegates text response work to `CB_ADAPTER_CLAUDE`. |

`CB_AGENT_UTIL.append_message` and `append_array` return JSON arrays; assign the returned value at each call. The private Claude system-block helper follows the same convention. `CB_AGENT.get_ai_model_config` remains private and returns `JSON_OBJECT_T` with signature, URL, API key, model, and numeric token limit.

Install `CB_AGENT_UTIL` before the specifications of `CB_MEMORY`, `CB_AGENT`, and `CB_CONVERSATION`, which share its recall default of 14. See [deployment order](clob-deployment.md).
