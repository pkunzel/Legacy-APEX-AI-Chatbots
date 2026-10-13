# Current State

## Goal

This project is an Oracle Database / APEX-oriented chatbot proof of concept for
token-efficient agents that can hold longer conversations while maintaining
context through summarization and vector recall.

Phase 1 focuses on database objects and business rules. The code should allow a
caller to create multiple chatbots, talk to each bot, store user and assistant
messages, summarize conversation rows into memory, and recall summarized memory
when generating future replies.

## Phase 1 Scope

- Raw provider credentials may be stored in `CB_AI_MODELS`.
- APEX application exports are maintained separately and are not kept here.
  The target is APEX 26.1.
- The application layer owns screen flow, page items, button behavior, and
  model selection. `CB_CONVERSATION.submit_turn` owns the user-message,
  response-generation, and assistant-message persistence workflow. Image
  metadata enrichment is a separate `CB_AGENT` call.
- Vector embeddings are saved in `MESSAGE_EMBEDDING` as `vector(384, float32)`
  and used for memory recall, but no vector index is required yet.
- Chatbot-owned images have text-definition embeddings in
  `IMAGE_DEFINITION_EMBEDDING`. An assistant reply's extracted image-search
  term selects the closest image for display through cosine vector distance.
- Multiple end users and multiple conversation threads per bot are out of scope.
  `CHATBOT_ID` represents one conversation thread per bot for this POC.
- System instructions live only in `CB_CHATBOTS.PROMPT`; system messages are not
  stored in `CB_CHATBOT_CONVERSATIONS` for this POC.

## Confirmed Capabilities

- DML works for the core tables.
- A caller can create multiple chatbot definitions in `CB_CHATBOTS`.
- A caller can create model configurations in `CB_AI_MODELS`.
- A caller can insert, edit, and delete conversation records in
  `CB_CHATBOT_CONVERSATIONS`.
- A caller can save a user message, call `CB_AGENT.get_text_response`, receive a
  response from at least two different LLM configurations, and save the response
  as an assistant message.
- A caller can use `CB_AGENT.create_summary` to summarize older unsummarized
  messages into `CB_CHATBOTS.CURRENT_SUMMARY` and mark included rows summarized.
- A caller can archive a complete live transcript, running summary, and summary
  prompt into one `CB_CHATBOT_ARCHIVES` row without changing the live
  conversation.
- An APEX BLOB item can display the image semantically closest to the latest
  available assistant image-search term; lookup failure or no match returns null.

## Runtime Chat Flow

1. The caller invokes `CB_CONVERSATION.submit_turn` with a new user message, or
   with a blank message to generate another response for the latest user message.
2. `CB_CONVERSATION` saves a nonblank user message or locates the latest live
   user message for regeneration.
3. The before-row trigger populates `MESSAGE_EMBEDDING` by calling
   `CB_MEMORY.embed_message`. If embedding fails, `CB_MEMORY` writes the error
   to `CB_LOGS`, returns null, and allows the message write to continue.
4. `CB_CONVERSATION` invokes `CB_AGENT.get_text_response` using the current
   user-message row and selected `CB_AI_MODELS.ID`.
5. `CB_AGENT` recalls summarized messages through `CB_MEMORY.get_recalled_messages`.
6. `CB_AGENT` builds provider-neutral system-context JSON from the bot prompt,
   global context, current summary, and recalled memory, alongside
   unsummarized conversation rows.
7. `CB_AGENT` creates a provider subtype and returns the assistant text.
8. `CB_CONVERSATION` saves the assistant reply to `CB_CHATBOT_CONVERSATIONS`
   without image-search metadata.
9. `CB_CONVERSATION` creates a private savepoint and counts this bot's unsummarized
   message rows. At 30 or more it calls `CB_AGENT.create_summary` with the current
   model, retaining the newest 12 rows. Failures roll back summary work, preserve
   the saved turn, and are logged without failing the chat call.
10. A separate APEX Ajax call invokes
   `CB_AGENT.populate_latest_image_definition` to derive and save image-search
   metadata for the latest assistant message.
11. On page render or image-region refresh, an APEX BLOB item can call
   `CB_CONVERSATION.get_current_image_blob(:PXX_CHATBOT_ID)`. The function
   uses the newest assistant row having an image-search-term embedding and cosine shorthand (`<=>`) to
   select the closest `CB_CHATBOT_IMAGES` definition for that chatbot.
   No eligible embedding, no matching image, and lookup errors return null.

`CB_AGENT.get_text_response` does not insert the assistant reply. Neither it,
`CB_AGENT.populate_latest_image_definition`, nor `CB_CONVERSATION.submit_turn`
commits; transaction boundaries belong to the caller.

Conversation messages, provider text, recall JSON, transcripts, and archives use
CLOB throughout. Embedding and provider model limits are separate from storage.

## Retrieval Design

`CB_AGENT.get_text_response` expects the current saved user-message ID instead
of raw user text. The current user message remains part of the unsummarized
transcript, and the ID is used to load its embedding for conversation memory
recall.

`CB_MEMORY.get_recalled_messages` returns a CLOB containing a JSON array of
`role`/`content` objects, or null when no messages are recalled. It uses
`CB_AGENT_UTIL.append_message` to preserve speaker roles and JSON escaping.
Selection still uses cosine similarity and the requested message limit; the
selected messages are then presented in ID order.

`CB_AGENT` prefixes that array with attribution guidance inside retrieved
context. Recalled messages are historical evidence with possible gaps, and
assistant statements do not establish user agreement or confirmation. Both
adapters receive this section as text; recalled objects remain separate from
the live message array. Claude keeps this section uncached.

Provider context is assembled semantically in this order:

1. Bot system prompt from `CB_CHATBOTS.PROMPT`.
2. Global context from `CB_CHATBOTS.GLOBAL_CONTEXT`, when present.
3. Current summary from `CB_CHATBOTS.CURRENT_SUMMARY`, when present.
4. Recalled summarized conversation messages, when present.
5. Unsummarized conversation rows from `CB_CHATBOT_CONVERSATIONS`, including the
   current user message.

`CB_AGENT` sends items 1-4 as a structured system-context JSON object. The
OpenAI-compatible adapter flattens it into the legacy single system message.
The Claude adapter sends separate system content blocks and uses explicit
five-minute prompt-cache breakpoints after the stable prompt/global-context
prefix and after the current summary. Recalled memory is dynamic and therefore
has no cache marker. The Claude adapter writes available cache usage counts to
`APEX_DEBUG`; it does not persist them.

Because dynamic recalled memory is still sent as top-level Anthropic system
content before conversation messages, this phase does not cache the growing
conversation-history prefix.

Because the current message is already in the unsummarized transcript,
`CB_AGENT` passes `null` for the adapter-level `p_user_message`. The adapters
still support a non-null `p_user_message` for direct package tests.

Conversation memory recall candidates are summarized rows only:
`IS_SUMMARIZED = 'Y'`. This keeps the live transcript and recalled memory from
duplicating each other. Both user and assistant messages are eligible for
recall.

## Summary Design

`CB_AGENT.create_summary` summarizes older unsummarized rows while preserving the
latest `p_keep_latest_message_count` unsummarized rows in live history.
Eligibility is based on `ID` order, regardless of role.

The summary call uses the same provider abstraction as chat. It loads
`CB_CHATBOTS.SUMMARY_PROMPT`, raises an error when the summary prompt is blank,
sends the eligible transcript as a single user message, appends the raw model
response to `CB_CHATBOTS.CURRENT_SUMMARY` without separators or timestamps, and
sets `IS_SUMMARIZED = 'Y'` plus `SUMMARIZED_DATE = SYSDATE` for the included
rows.

The package does not commit, so APEX or the caller controls transaction
boundaries.

### Automatic summary policy

The repository implementation checks after every successful `submit_turn`,
including blank-message regeneration. The threshold is 30 unsummarized message
rows belonging to that chatbot; it counts both user and assistant rows, not
turns or all historical rows. At or above the threshold, automatic summary keeps
the newest 12 rows by ID. The original text and embeddings are retained for recall.
Direct inserts and updates do not invoke automatic summarization.

The automatic call reuses the current chat model and `SUMMARY_PROMPT`. It omits
the token override so the model's configured/default output limit applies.
The synchronous extra call adds latency to threshold turns. Manual calls still
default to retaining 10 rows.

`CB_CONVERSATION` uses `cb_conv_auto_summary_sp`, created after assistant
persistence, to undo partial automatic-summary changes on failure. It captures
the error stack and backtrace before rolling back, then attempts to log the
chatbot ID and helper location in `CB_LOGS` and `APEX_DEBUG`. Logging errors are
suppressed. The saved turn remains in the caller transaction, and summary is
retried after the next successful turn while the count remains at least 30.
The caller's final rollback also removes these logs. This POC assumes sequential
turns per chatbot; concurrent submissions are outside this change.

Runtime compilation and validation of this feature remain user-owned. The
[controlled validation fixtures](../tests/README.md) exercise the real packages
in an isolated schema without external provider or embedding calls.

## Current Decisions

| Topic | Decision |
| --- | --- |
| Scope | Multiple chatbot proof of concept with one conversation thread per bot. |
| Caller | APEX or another caller invokes `CB_CONVERSATION.submit_turn` to save a user question and its response, then asynchronously invokes `CB_AGENT.populate_latest_image_definition` for image metadata. |
| Chat persistence | `CB_AGENT.get_text_response` only returns the model response; `CB_CONVERSATION.submit_turn` inserts user and assistant messages without image metadata. |
| Conversation ordering | `ID` order is good enough for the POC. |
| Users | Multiple users are out of scope for Phase 1. |
| Providers | Calls can route through Claude or OpenAI-compatible providers such as Novita. |
| Provider strategy | Novita remains OpenAI-compatible because the project maps web-service signatures, not individual providers. |
| Credentials | `CB_AI_MODELS.API_KEY` stores the raw provider secret for now. `CB_AGENT` formats provider-specific request headers at runtime. |
| Embeddings | Generated by `CB_MEMORY` through `APEX_AI.GET_VECTOR_EMBEDDINGS` using service static ID `db_onnx_model`, then stored as `vector(384, float32)`. |
| Message storage | Conversation `MESSAGE` is CLOB, with no application character cap or silent truncation. |
| Message vectorization | Every message role is vectorized, including user and assistant rows. |
| Embedding failures | Embedding failures are logged to `CB_LOGS` and do not block conversation message DML. |
| Update behavior | Updating a message updates its vector through the trigger. It does not call the LLM or create another assistant response. |
| Assistant persistence | `CB_CONVERSATION.submit_turn` inserts the assistant message after `CB_AGENT.get_text_response`; `CB_AGENT.populate_latest_image_definition` later updates the latest assistant row's image metadata. |
| Archive behavior | `CB_CONVERSATION.archive_chat` snapshots the whole transcript as JSON plus the chatbot metadata, running summary, and summary prompt in `CB_CHATBOT_ARCHIVES`; it does not delete messages or clear the running summary. |
| Clear behavior | `CB_CONVERSATION.clear_conversation` separately deletes live messages and clears `CURRENT_SUMMARY`; it does not archive first. |
| Chatbot image display | `CB_CONVERSATION.get_current_image_blob` uses the newest assistant row with a non-null image-search-term embedding and same-chatbot image-definition embeddings. No match or lookup error returns null. |
| Conversation memory input | Memory recall uses the saved/current message embedding provided through `p_current_message_id`. |
| Conversation memory source | Memory recall retrieves only summarized rows, while all unsummarized rows stay in live history. |
| Summary ownership | `CB_AGENT.create_summary` owns summary creation because it is not an ordinary page DML process. |
| Automatic summary | After a saved reply, `CB_CONVERSATION` summarizes at 30 or more unsummarized rows, keeping 12 with the current chat model. Failures preserve the turn and retry on the next successful turn. |
| Summary append | Summary creation appends the raw LLM summary text to `CURRENT_SUMMARY`; no timestamp header or structured separator is added. |
| Summary cutoff | Summary creation takes `p_keep_latest_message_count` and summarizes older unsummarized rows by `ID`, regardless of role. |
| Summary model | Summary creation accepts either direct provider/model parameters or a `CB_AI_MODELS` row ID. |
| Summary flags | Summary creation summarizes both user and assistant rows, then marks all included rows as summarized. |
| Delete prevention | Delete prevention is not needed for the POC. |
| Role constraint | A database role check constraint is not needed for the POC. |
| Thread model | `CHATBOT_ID` alone identifies the single conversation thread per bot. |
| System instructions | System instructions live only in `CB_CHATBOTS.PROMPT`. |
| Model configuration | Callable model configurations live in `CB_AI_MODELS`. |
| Provider signature validation | `CB_AI_MODELS.SIGNATURE_TYPE` is intentionally unconstrained; `CB_AGENT` validates signatures it can route. |
| Model selection | Model choice remains runtime/page-level. Chatbots do not store a default model ID yet. |
| Facade API | `CB_AGENT` keeps direct provider-parameter functions and adds `p_model_id` overloads for chat and summary. |
| Install target | Plain SQL Workshop install is the target for this POC. |
| File organization | Keep files grouped as they are today. |
| Script naming style | Future cleanup should normalize scripts toward unquoted lowercase DDL. |
