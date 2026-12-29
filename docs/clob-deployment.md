# CLOB deployment and verification

The OpenAI-only refactor assumes conversation `MESSAGE` is already CLOB.
The upgrade adds nullable JSON metadata in a CLOB and retains the existing vector column. Use the
[tracked upgrade procedure](../deployment/README.md). Earlier files under ignored
`database objects/migrations/` are not part of this tracked installation.

## Retained behavior

Message persistence, OpenAI payload/response text, recalled role/content JSON,
summary transcripts/append, and archives remain CLOBs. The adapter preserves
think-block removal and outer-whitespace cleanup. Image requests receive the
entire assistant CLOB; generated terms remain bounded to 300 characters.

Error formatting returns complete characters within 2048 bytes. HTTP status
checks and OpenAI diagnostics remain. Packages leave transactions with the caller;
automatic summary failures roll back only work after the post-reply savepoint.

The `db_onnx_model` service receives complete messages; model limits still apply.
Embedding failures retain logging/null behavior. Vectors must remain 384 FLOAT32.

## APEX verification

Exports are maintained separately and the caller audit remains pending.

- Migrate former signature/URL/key/model calls to model-ID APIs.
- Preserve CLOB page-item session state, process locals, JSON, and Ajax input.
  Review client limits, request sizes, reports, and plugin buffers.
- Verify chat/regeneration, manual/automatic summaries, image enrichment/display,
  archive, clear, and caller rollback with the existing commit/rollback ownership.
- Check long messages end to end, summary retention/retry, and image-model selection.

The public image retrieval API is `get_current_image_blob`. The earlier reported
APEX `get_chatbot_image` reference remains unverified. The unused private helper
has been removed from repository source; it was never part of the public package
specification. Audit any separately deployed function with that name.

[Controlled fixtures](../tests/README.md) cover long CLOBs and rollback behavior.
Source checks do not establish Oracle compilation/runtime correctness.
Database tests, live HTTP/embeddings, and APEX checks were not run in this
repository-only task.
