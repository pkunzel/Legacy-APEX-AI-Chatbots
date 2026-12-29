# Current State

This describes repository source behavior. Oracle compilation, disposable
fixture execution, external caller audit, and APEX validation are pending.

## Ownership and scope

Oracle Database / APEX 26.1 POC with multiple bots and one conversation per bot.
APEX exports, multi-user/thread support, and Responses API migration are outside
this refactor. Configurable endpoints retain OpenAI-compatible Chat Completions.

`CB_CONVERSATION` owns message persistence, regeneration, automatic summary,
archive, clear, and contextual image lookup. `CB_AGENT` builds context,
generates replies/summaries, and enriches image metadata. It calls the OpenAI
adapter directly through one private configuration/request helper.
`CB_AGENT_UTIL` retains shared JSON/context/HTTP/error helpers; `CB_MEMORY`
retains embeddings and recall. No Claude adapter or provider types are installed.

## Context and configuration

The saved current user message's embedding drives recall. Context order is bot
prompt, optional global context, running summary, attributed recalled messages,
then unsummarized history excluding system rows. The first four remain structured
JSON flattened into one system message. The current user is already in history,
so chat passes no additional user text.

Recall defaults to five same-bot summarized matches with embeddings. Each adds
its immediate same-bot neighbors in ID order if summarized, even without vectors.
Overlaps are returned once. The count parameter limits matches before expansion.
Similarity selects candidates and ID order preserves presentation. CLOB
role/content JSON retains user/assistant attribution and escaping.

The public agent surface is model-ID `get_text_response` and `create_summary`
plus `populate_latest_image_definition` and `extract_message_metadata`.
Extraction uses the running summary and live history to resolve references
before each new message insert. Direct inserts can supply JSON or omit it.
Changing only the text clears stale metadata. Metadata-only edits re-embed.
Former direct-parameter overloads and Claude-only constants are removed.
OpenAI constants remain public. The model loader is private and returns
`JSON_OBJECT_T`. It accepts trimmed/uppercased `OPENAI`, `OPENAI_COMPATIBLE`,
or `OPENAI_COMPAT` only, rejecting other/blank signatures before HTTP.
SQL NULL is also forbidden by the real table constraint. Rows are not rewritten.

The context JSON keys (`instructions`, `global_context`, `conversation_summary`,
`retrieved_context`) and parser are private to `CB_AGENT_UTIL`. Shared callers
use `build_system_context` and `flatten_system_context`; unused parser exposure
from the former multi-provider architecture has been removed.

One private request helper resolves explicit override, model tokens, then 10000.
It trims the stored key and preserves an existing case-insensitive Bearer prefix.
Shared HTTP clears headers and sets JSON Content-Type and Authorization.
Its public helper now accepts URL, key/header value, request CLOB only.

## Summaries and transactions

Manual summary retains 10 newest unsummarized rows by default, regardless of role.
The eligible CLOB transcript includes speaker labels and the existing summary.
Raw output is appended without separators; rows are flagged and dated.
Original messages/embeddings remain available for recall.

After every successful saved reply, including regeneration, automatic summary
runs at 30 or more same-bot unsummarized rows and keeps the newest 12 by ID.
At 30, the oldest 18 are summarized. It uses the current chat model and summary
prompt, omitting the chat token override. Threshold turns wait for an extra call.
Direct DML does not invoke the policy.

Failure rolls back summary work to the private post-reply savepoint. The reply
remains saved, diagnostics are attempted in `CB_LOGS`/`APEX_DEBUG`, and logging
failures are suppressed. The next successful turn retries. A blank manual
summary prompt raises; automatic handling logs it.

All message/response/summary/recall/archive text remains CLOB. Archive snapshots
the complete transcript and bot metadata without altering live data. Clear
independently deletes live messages and clears the running summary. Packages
do not commit. Caller rollback also removes failure logs. Turns are sequential.

## Images and embeddings

Image enrichment uses `IMAGE_LLM_MODEL_ID` and `IMAGE_DEFINITION_PROMPT`
independently of the current chat model, sending the entire assistant CLOB.
Model tokens or 10000 apply. Search terms remain capped at 300 characters and
are embedded through `CB_MEMORY`.

No assistant, blank assistant text, or complete metadata is a no-op.
An existing term lacking an embedding is embedded without HTTP.
Generation/configuration failures retain existing best-effort logging.

Image lookup uses the newest available assistant image-term embedding and
same-bot image definitions with cosine distance. No match/failure returns null.
The eligible row can precede the latest assistant while enrichment is pending.

Embeddings use APEX service `db_onnx_model` and remain `vector(384, float32)`.
Embedding failures log and return null, allowing message persistence.
Model limits are separate from CLOB storage; input is not silently truncated.
