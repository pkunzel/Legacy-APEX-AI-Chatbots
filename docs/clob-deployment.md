# CLOB deployment and verification

The implementation targets APEX 26.1. The user owns database deployment,
compilation, embedding-service checks, and APEX testing. No database connection
was used for this change.

## Source changes

Conversation MESSAGE storage and its anchored PL/SQL parameters/variables are
CLOB. Embedding normalization retains complete CLOB input. Both provider
adapters extract generated text with JSON_OBJECT_T.get_clob. Assistant
persistence, role/content recall JSON, summary transcripts, and archive JSON
retain the complete text. Whitespace checks for conversation/context text scan
the CLOB rather than a VARCHAR2 prefix. Image-search terms and image definitions
retain their existing bounded types and selection behavior.

All recall entry points use CB_AGENT_UTIL.gc_recall_message_count (14).
Manual summary retention remains 10; automatic summarization now retains 12 at
the 30-row threshold. JSON append helpers return their resulting arrays;
callers assign the return value. A null/empty source appends nothing; a null
target still cannot accept an appended element. Inputs are cloned before
mutation. The private model-config helper returns JSON_OBJECT_T, with numeric
max_tokens and string-valued connection fields.

CB_AGENT_UTIL.format_error_message accepts CLOB and returns a complete-character
prefix within 2048 bytes for RAISE_APPLICATION_ERROR. It is used for constructed
exception messages, including HTTP diagnostics and summary provider errors.
Existing error numbers, provider diagnostic strings, and CLOB logging paths
remain in place. Application packages do not commit. `CB_CONVERSATION` now rolls
back only automatic-summary work to its private post-reply savepoint on failure;
final transaction ownership stays with the caller.

## Existing installations

Use [001_conversation_message_clob.sql](../database%20objects/migrations/001_conversation_message_clob.sql)
instead of rerunning table-creation scripts.

1. Back up the table data and metadata. Record constraints, indexes, grants,
   annotations/comments, dependent objects, and trigger source/status. Confirm
   the deployed conversation trigger matches the repository's INSERT OR UPDATE
   OF MESSAGE behavior. Custom MESSAGE metadata needs a tailored migration.
2. Stop all application, job, and integration writers for the entire migration
   and package reinstall. Use a dedicated deployment session. The initial table
   lock detects active DML but cannot span Oracle's implicit DDL commits; it is
   not a substitute for the maintenance window.
3. Run migration 001 as the owner. It checks the original column, rejects
   unsupported dependencies, adds a CLOB column, copies using TO_CLOB, and
   compares every complete value with DBMS_LOB.COMPARE before removing the
   original column. Only the staging column is updated, so the repository's
   message trigger does not re-embed existing messages.
4. The migration renames the verified column, restores the original NOT NULL
   constraint name and repository annotations, and verifies the row count.
   The table, identity sequence, other constraints, indexes, embeddings, and
   trigger enabled/disabled state is retained. The conversation trigger uses
   BEFORE INSERT OR UPDATE with an internal INSERTING OR UPDATING('MESSAGE')
   guard because a CLOB cannot appear in UPDATE OF. MESSAGE becomes the last column;
   external positional INSERT/SELECT-* consumers must be reviewed.
5. Run [002_reinstall_clob_packages.sql](../database%20objects/migrations/002_reinstall_clob_packages.sql)
   in SQLcl/SQL*Plus, or run its listed source files individually in SQL Workshop.
   It installs CB_AGENT_UTIL first, then dependent specs/bodies, recompiles the
   provider types and existing triggers, lists USER_ERRORS, and fails if scoped
   objects remain invalid. Trigger enabled/disabled states are preserved.
6. Compare metadata/status with the backup, run the SQL fixtures below, and
   validate APEX before resuming writers.

The migration is intentionally a one-time script. DDL commits implicitly.
On failure before cutover, the original MESSAGE still exists; inspect the
staging column and failure before continuing. On a failure during cutover, the
verified text is in MESSAGE_CLOB_MIG or the renamed CLOB MESSAGE; keep the app
offline, inspect completed statements and restore missing metadata/recompile.
Do not blindly rerun, drop staging data, or convert long new messages back to
VARCHAR2. Restore from the backup if recovery is required.

For fresh installations, use the updated table scripts. Install tables before
packages; install CB_AGENT_UTIL before CB_MEMORY, CB_AGENT, and CB_CONVERSATION
specifications. Provider type specifications precede their bodies; their bodies
still depend on CB_AGENT's constants and the adapters. No dependency redesign
is included.

## Embedding API and model limits

APEX 26.1 documents the service-ID overload of GET_VECTOR_EMBEDDINGS with CLOB
input. See section 3.9 of the [Oracle APEX 26.1 API reference](https://docs.oracle.com/en/database/oracle/apex/26.1/aeapi/oracle-apex-api-reference.pdf#page=69).

The configured db_onnx_model vector provider and its underlying model determine
input/token limits; the model and its deployment configuration are not supplied
here, so no numeric model limit is asserted. CLOB support does not imply
unlimited model input. The package passes the complete message without
truncation or chunking. Existing embedding failures are logged and return null,
allowing message persistence; provider/model-side truncation must be checked
separately. Stored vectors still require 384 FLOAT32 dimensions.

## APEX application changes

APEX exports are absent. Apply and verify these changes in the application:

- Set message page items that carry long text to Session State Data Type CLOB,
  using an item type that supports it. Remove obsolete message-length
  validations/client limits; review dynamic actions, request-size limits,
  report rendering, and any plug-in buffers.
- Keep process locals and return values CLOB. Submit the message item with the
  request, including Page Items to Submit for Ajax. Read it using a CLOB bind or
  APEX_SESSION_STATE.GET_CLOB. Avoid V/APEX_UTIL.GET_SESSION_STATE and scalar
  Ajax x01-style parameters for message text.
- Preserve CLOB when serializing JSON or rendering replies; do not route the
  complete message through VARCHAR2, DBMS_LOB.SUBSTR, or a single HTP scalar
  output call. Verify the actual chat component supports long text.
- Leave commit/rollback decisions with the existing APEX/caller workflow.
  Regeneration, image-enrichment timing, and metadata invalidation are unchanged.

APEX documents CLOB page-item state and its CLOB getter in
[APEX_SESSION_STATE](https://docs.oracle.com/en/database/oracle/apex/26.1/aeapi/APEX_SESSION_STATE.html);
[GET_SESSION_STATE](https://docs.oracle.com/en/database/oracle/apex/26.1/aeapi/GET_SESSION_STATE-Function.html)
returns VARCHAR2.

Example process input after setting the item's CLOB state and submitting it:

```sql
begin
   cb_conversation.submit_turn(
      p_model_id     => :PXX_MODEL_ID,
      p_chatbot_id   => :PXX_CHATBOT_ID,
      p_user_message => apex_session_state.get_clob('PXX_MESSAGE')
   );
end;
```

The repository's public image API is get_current_image_blob. It uses the newest
assistant row having an image-search-term embedding, which can precede the newest
assistant row if enrichment has not completed. It returns null on no match or
lookup failure. The reported APEX call to get_chatbot_image remains a user
follow-up: that helper is private in this repository and has not been changed.

## Verification report

Offline source checks passed: 77 checks covering public spec/body signatures,
function-return conventions, shared recall defaults, summary retention, CLOB
storage/getters, removed truncation points, source headers, and caller-owned
transactions. Git whitespace checks also passed. These checks do not establish
Oracle compilation or runtime correctness.

The first standalone migration run reported ORA-25006 at trigger recompilation
after the table conversion completed. The corrected
[single-file update](../database%20objects/migrations/update_tables_and_triggers.sql)
recognizes an already-converted NOT NULL CLOB column and repairs the trigger
without copying or deleting messages again. Unexpected staging columns or
other partial states stop for inspection. Oracle documents the restriction in
[ORA-25006](https://docs.oracle.com/en/error-help/db/ora-25006/).

User-run checks supplied:

- [recalled-memory-validation.sql](../tests/recalled-memory-validation.sql):
  ordering, filtering, roles, and escaping with the updated local helper.
- [clob-validation.sql](../tests/clob-validation.sql): text exceeding 32767
  characters, multibyte content, JSON getter paths, immutable array inputs,
  and 2048-byte exception boundaries; no network or table writes.
- [clob-persistence-validation.sql](../tests/clob-persistence-validation.sql):
  long-message persistence, 14-of-16 recall, and complete archive JSON.
  Normal embedding triggers run; fixture DML is rolled back.

Not executed by the assistant: database compilation, the SQL fixtures (including the revised
recall fixture), migration against existing data, embedding services, provider
HTTP calls, or APEX integration. These are explicitly left to the user.

For provider integration, use a controlled test endpoint returning known text
longer than 32767 characters in OpenAI choices[0].message.content and Claude
content text blocks. Compare the returned and persisted CLOBs end to end,
allowing OpenAI's existing think-block removal/outer-whitespace cleanup.
Capture a summary request with long stored messages to verify the complete
transcript reaches the provider. Exercise HTTP errors with multibyte bodies
and compare the exception number and message byte length. Confirm the image
enrichment request receives the entire assistant message while its generated
search term retains the existing 300-character bound.
