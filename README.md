# Legacy AI Chatbots

Oracle Database chatbot proof of concept for a single APEX 26.1 application.

The project stores:

- chatbot definitions and prompts
- chatbot display images and searchable product images
- AI model connection settings
- conversation messages and embeddings

It exposes `CB_AGENT` for provider-backed responses and `CB_CONVERSATION` for
conversation lifecycle actions such as submitting a turn, archiving, clearing,
and selecting a contextual display image.

## What This Project Does

The current design is intentionally provider-neutral:

1. The APEX app calls `CB_CONVERSATION.submit_turn` with a message, or a blank
   message to regenerate a response for the latest user message.
2. `CB_CONVERSATION` saves a supplied user message and calls `CB_AGENT` with a
   model configuration row.
3. `CB_AGENT` loads the bot prompt, current summary, unsummarized history, and recalled summarized messages.
4. The provider subtype delegates request construction and HTTP execution to `CB_ADAPTER_OPENAI` or `CB_ADAPTER_CLAUDE`.
5. `CB_AGENT.get_text_response` returns assistant text only.
6. `CB_CONVERSATION` saves the assistant message after the call without waiting
   for image metadata.
7. When at least 30 unsummarized message rows remain, `CB_CONVERSATION` calls
   `CB_AGENT.create_summary` with the current chat model, keeping the newest 12.
   Summary failures preserve the saved turn and are logged for retry on the next turn.
8. A later APEX Ajax call invokes `CB_AGENT.populate_latest_image_definition`
   to derive and save image-search metadata for the latest assistant message.
9. An APEX BLOB item can retrieve the image whose definition is closest to the
   newest assistant row with an image-search-term embedding through
   `CB_CONVERSATION.get_current_image_blob`. No match or lookup failure returns null.

## Repository Layout

The scripts are grouped by object type:

- `database objects/tables/`
- `database objects/types/`
- `database objects/type bodies/`
- `database objects/packages/`
- `database objects/package bodies/`
- `database objects/triggers/`

Key objects:

| Object | Purpose |
| --- | --- |
| `CB_CONFIG` | Stores application-wide image visibility and default-avatar configuration. |
| `CB_LOGS` | Stores POC diagnostics within the caller transaction. |
| `CB_CHATBOTS` | Stores chatbot definitions, display image metadata, prompts, welcome text, and running summary text. |
| `CB_CHATBOT_IMAGES` | Stores chatbot-owned images, image definitions, and definition embeddings for searchable product context. |
| `CB_AI_MODELS` | Stores provider URL, API key, model name, signature type, and optional default token limit. |
| `CB_CHATBOT_CONVERSATIONS` | Stores conversation messages, role, embedding, summary flag, and timestamps. |
| `CB_CHATBOT_ARCHIVES` | Stores complete transcript snapshots as JSON, with chatbot prompt, name, running-summary, and summary-prompt snapshots. |
| `CB_PROVIDER_T` | Abstract provider contract used for polymorphic dispatch. |
| `CB_OPENAI_PROVIDER_T` | Concrete OpenAI-compatible provider subtype. |
| `CB_CLAUDE_PROVIDER_T` | Concrete Anthropic/Claude provider subtype. |
| `CB_AGENT` | Public facade for chat responses and summaries. |
| `CB_CONVERSATION` | Conversation lifecycle facade for submit/regenerate, archive, clear, and contextual BLOB image retrieval. |
| `CB_AGENT_UTIL` | Shared validation, JSON, and HTTP helper package. |
| `CB_MEMORY` | Embedding and semantic recall helpers. |
| `CB_CHATBOT_CONVERSATIONS_BIU` | Trigger that maintains message embeddings. |
| `CB_CHATBOT_IMAGES_BIU` | Trigger that maintains image definition embeddings. |

## Runtime Flow

### Chat

`CB_CONVERSATION.submit_turn` saves or locates the current user-message row, then
calls `CB_AGENT.get_text_response` and immediately saves the assistant response.
The agent uses the user row's embedding for memory recall and assembles the
request context in this order:

1. `CB_CHATBOTS.PROMPT`
2. `CB_CHATBOTS.GLOBAL_CONTEXT`, when present
3. `CB_CHATBOTS.CURRENT_SUMMARY`, when present
4. recalled summarized messages
5. live unsummarized conversation rows

Recalled memory preserves each stored speaker role as a `role`/`content` JSON
object. The closest summarized messages are selected by similarity, then shown
in ID order. Attribution guidance identifies these as historical evidence with
possible gaps; an assistant proposal does not establish user acceptance.

`CB_AGENT` passes the first four items to provider adapters as one structured,
provider-neutral system-context JSON object. OpenAI-compatible adapters flatten
the object back into one system message. Claude sends separate Anthropic system
blocks: it caches the stable prompt/global-context prefix and adds a second
cache breakpoint after the running summary. Retrieved memory is intentionally
uncached. Claude cache diagnostics are written to `APEX_DEBUG` from the
provider response usage fields; the default cache lifetime is five minutes.

### Summary

`CB_AGENT.create_summary` summarizes older unsummarized rows, appends the model output to `CB_CHATBOTS.CURRENT_SUMMARY`, and marks the included rows as summarized.

After each successful `submit_turn`, including regeneration, automatic
summarization runs synchronously when that bot has at least 30 rows with
`IS_SUMMARIZED = 'N'`. It keeps the newest 12 rows by ID and retains all original
messages and embeddings for recall. At exactly 30, the oldest 18 are summarized.
The current chat model and the bot's `SUMMARY_PROMPT` are used; the summary uses
the model's configured token default rather than a chat-specific override.
Threshold turns wait for an extra model call before returning.

Summary failures, including a missing prompt, roll back only summary work to
the private savepoint created after the reply was saved. The completed turn is
preserved. Best-effort diagnostics go to `CB_LOGS` and `APEX_DEBUG`; logging
failures do not prevent the turn from returning. The next successful turn retries
while the count is at least 30. The caller still owns the final commit/rollback.
Direct message DML does not invoke this check; the POC expects sequential turns
for each bot. See [automatic summary validation](tests/README.md).

## Usage

The usual APEX flow is:

1. Call `CB_CONVERSATION.submit_turn`.
2. Refresh the chat and other page assets.
3. Invoke `CB_AGENT.populate_latest_image_definition` in a separate Ajax call.
4. Refresh the image region when that call completes.

Typical calls use either a saved model row or direct provider details:

```sql
CB_CONVERSATION.submit_turn(
   p_model_id   => :PXX_MODEL_ID,
   p_chatbot_id => :PXX_CHATBOT_ID,
   p_user_message => :PXX_MESSAGE
);
```

```sql
CB_AGENT.populate_latest_image_definition(
   p_bot_id => :PXX_CHATBOT_ID
);
```

```sql
select cb_conversation.get_current_image_blob(:PXX_CHATBOT_ID) as image
from dual;
```

## Dependencies

This project expects an Oracle Database and APEX environment with support for:

- `APEX_AI`
- `APEX_WEB_SERVICE`
- `APEX_DEBUG`
- `UTL_HTTP`
- object types and polymorphic methods
- the `VECTOR` datatype used for embeddings

The embedding helper uses the APEX AI service static ID `db_onnx_model`.

## Notes

- The project is scoped to one chatbot proof of concept for one APEX application.
- `CB_AGENT` does not insert assistant messages directly; `CB_CONVERSATION.submit_turn` owns chat-turn persistence. `CB_AGENT.populate_latest_image_definition` later enriches the latest assistant row with image metadata.
- Archive and clear are intentionally separate operations: archiving is non-destructive.
- Semantic image selection compares the newest available assistant image-search-term embedding with image-definition embeddings using cosine distance; no match or lookup failure returns null.
- Conversation memory is based on summarized rows only.
- Message embeddings are maintained by trigger, not by the provider adapters.
- `CB_AI_MODELS.API_KEY` stores the raw secret, and the packages format provider-specific headers at runtime.
- Claude prompt caching does not currently cache conversation history because
  retrieved context changes before the message array in the Anthropic request.

## Known Gaps

- The fixed `vector(384, float32)` embedding columns require the configured
  embedding service to continue returning compatible vectors.
- Network ACL, wallet, and certificate setup are not documented here yet.
- SQL export packaging and Liquibase support are not part of this repository snapshot.

## Project Map

For a deeper object-by-object breakdown, see [PROJECT_MAP.md](PROJECT_MAP.md).

See [CLOB deployment and verification](docs/clob-deployment.md) for the existing-installation migration, APEX changes, and validation steps.

All recall entry points default to 14 messages through `CB_AGENT_UTIL.gc_recall_message_count`.
Automatic summary retention is 12 rows; direct manual summary calls still default
to 10. A blank summary prompt raises an error in direct calls and is logged by
the automatic summary handler.
