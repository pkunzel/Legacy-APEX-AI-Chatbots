# Object Map

Sources live under `database objects/`, grouped by tables, packages, package
bodies, and triggers. No provider type hierarchy is installed.

## Tables

| Object | Source | Purpose |
| --- | --- | --- |
| `CB_CONFIG` | `tables/cb_config.sql` | Image visibility/avatar settings. |
| `CB_AI_MODELS` | `tables/cb_ai_models.sql` | Endpoint, credential, model, signature, token limit, selector settings. |
| `CB_CHATBOTS` | `tables/cb_chatbots.sql` | Bot definition, prompts, summary, display image, image model. |
| `CB_CHATBOT_CONVERSATIONS` | `tables/cb_chatbot_conversations.sql` | CLOB messages, JSON references, roles, vectors, summary flags/dates, image metadata. |
| `CB_CHATBOT_IMAGES` | `tables/cb_chatbot_images.sql` | Bot-owned images and embedded definitions. |
| `CB_CHATBOT_ARCHIVES` | `tables/cb_chatbot_archives.sql` | Transcript JSON and bot/prompt/summary snapshots. |
| `CB_LOGS` | `tables/cb_logs.sql` | Caller-transaction diagnostics; retained keyless POC design. |

## Packages

Each has `packages/<name>.sql` and `package bodies/<name>.plb`.

| Package | Responsibility |
| --- | --- |
| `CB_AGENT_UTIL` | Shared context/JSON, validation, errors, fixed OpenAI HTTP headers. |
| `CB_MEMORY` | Embedding and summarized-memory recall. |
| `CB_ADAPTER_OPENAI` | Chat Completions payload/response handling. |
| `CB_AGENT` | Model-ID replies/summaries, image enrichment; direct adapter calls. |
| `CB_CONVERSATION` | Submit/regenerate, automatic summary, archive, clear, image lookup. |

Model loading, the request helper, and utility context parsing/JSON-key constants remain private. JSON append helpers return
arrays; callers assign them. Recall defaults to five matches plus neighbors. HTTP takes URL,
Authorization value, and request CLOB.

## Triggers and installation

`triggers/cb_chatbot_conversations_biu.sql` embeds text and metadata on insert or changes to either field;
summary flag updates do not re-embed. `triggers/cb_chatbot_images_biu.sql` embeds
image definitions.

Fresh installation order: tables (config, models, bots, conversations, images,
archives, logs); utility specification/body; memory specification/body;
OpenAI adapter specification/body; agent specification/body; conversation
specification/body; both triggers. Inspect `USER_ERRORS` and status.

Existing applications use the [upgrade procedure](../deployment/README.md).
Do not rerun table creation. The pending external caller audit blocks deployment.
