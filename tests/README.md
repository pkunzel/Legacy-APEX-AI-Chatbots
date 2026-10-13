# Automatic summary validation

The automatic-summary fixtures exercise the repository's real `CB_CONVERSATION`,
`CB_AGENT`, provider adapters, `CB_MEMORY`, and embedding triggers. Local APEX API
doubles supply fixed provider JSON and 384-dimensional embeddings; they never
contact an external model or embedding service. This checks orchestration and
database state changes with deterministic responses, not live model quality or
APEX integration.

## Isolated fixture installation

Use a dedicated, empty Oracle 26ai schema named `CB_AUTO_SUMMARY_TEST`, with quota
and privileges to create tables, packages, types, and triggers. The user owns
schema provisioning and installation. Do not use the development application
schema or a SYS connection. Both scripts verify session user/current schema.

From the repository root, connect in SQLcl/SQL*Plus as that schema and run:

```text
@tests/install-auto-summary-fixture.sql
@tests/auto-summary-validation.sql
```

The installer refuses a nonempty schema, installs source files using relative
`@@` paths, lists `USER_ERRORS`, and stops if any object is invalid. It installs
local `APEX_AI`, `APEX_WEB_SERVICE`, and `APEX_DEBUG` doubles only in the disposable
schema. Installation DDL commits implicitly; an interrupted installation must be
inspected or the disposable schema recreated before retrying. No cleanup script
drops objects automatically.

The validation script performs no DDL or commits. It rolls back fixture data on
success or failure, verifies cleanup, and prints each passed scenario. It can be
rerun against the same installed fixture. Run it in a dedicated session with no
unrelated pending work. Schema objects and identity sequence advancement remain
after the run. Session-local request counters deliberately survive savepoint
rollback so retries and injected failures can be observed.

## Coverage

- Below, at, and above 30 unsummarized rows; newest 12 IDs and dates after summary.
- Repeat cycle after nine ordinary turns, summarized rows excluded from the count,
  chatbot isolation, blank-message regeneration, and direct-DML catch-up.
- Current chat model selection and configured summary output limit, independent
  of the chat override and the bot's image model.
- Missing prompt, provider error, retry, a fault after the real running-summary
  write, and failures in both database and debug logging.
- Original CLOB text exceeding 32767 characters, unchanged embeddings, continued
  recall, and no re-embedding when summary flags change.
- Caller rollback after success and failure, including removal of failure logs;
  failed chat responses do not trigger summaries.
- Manual retention default of 10 and both OpenAI-compatible and Claude adapters.

## Application deployment

For an existing application installation, deploy the updated `CB_CONVERSATION`
specification and then its body in the application owner's session. Dependencies
and public signatures are unchanged; no table migration is needed. Inspect:

```sql
select name, type, line, position, text
from user_errors
where name = 'CB_CONVERSATION'
order by type, sequence;

select object_name, object_type, status
from user_objects
where object_name = 'CB_CONVERSATION';
```

Both specification and body must be valid before APEX validation. Ensure each
bot has a usable `SUMMARY_PROMPT`. In APEX, confirm that a completed turn reaching
30 live rows leaves 12 unsummarized, adds threshold-turn latency, preserves all
original rows, and preserves the reply when summarization fails. APEX keeps
its existing commit/rollback ownership. Inspect failure records with
`CB_LOGS.LOCATION = 'cb_conversation.summarize_if_needed'` and `APEX_DEBUG`.

Database installation, fixture execution, and APEX validation were not performed
as part of source implementation. These remain user-owned.
