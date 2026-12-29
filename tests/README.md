# OpenAI and automatic-summary validation

The fixtures use real `CB_CONVERSATION`, `CB_AGENT`, `CB_ADAPTER_OPENAI`,
`CB_AGENT_UTIL`, `CB_MEMORY`, and embedding triggers. Local APEX doubles capture
request headers/payloads and return OpenAI JSON and fixed 384-dimensional vectors.
They never call a network service or use production credentials.

## Offline source checks

Run `tests/source-checks.py` with a Python 3 interpreter from any directory.
It checks retained signatures, absent obsolete references, all four direct
generation paths, transaction ownership, preserved lifecycle/memory behavior,
private routine callers, context API boundaries, installer paths/guards,
regression scenarios, and documentation links.
It does not compile or execute PL/SQL. Also run `git diff --check`.

On this machine the bundled interpreter can be invoked from PowerShell:

```powershell
& 'C:\Users\PauloKunzel\.cache\codex-runtimes\codex-primary-runtime\dependencies\python\python.exe' tests/source-checks.py
git diff --check
```

## Isolated Oracle fixture

Provision a dedicated, empty Oracle 26ai schema `CB_AUTO_SUMMARY_TEST` with quota
and privileges to create tables, packages, and triggers. The user owns provisioning
and installation. Never use the application schema or SYS. Both validation scripts
check session identity/current schema and valid fixture objects.

In a dedicated SQLcl/SQL*Plus session with no unrelated pending work, run from
the repository root:

```text
@tests/install-auto-summary-fixture.sql
@tests/auto-summary-validation.sql
@tests/openai-validation.sql
```

The installer requires an empty schema, follows relative includes, reports
`USER_ERRORS`, and rejects invalid objects. Its DDL commits implicitly.
Recreate an older fixture rather than trying to overwrite its objects. Interrupted
installations require inspection or recreation; no script drops the schema.

Validation has no DDL/commits and rolls back fixture data on success/failure.
Cleanup is asserted. Objects, identity sequence advancement, and session-local
request counters persist. Tests may be rerun in the same installed fixture.

## Retained automatic-summary coverage

- Below, at, and above 30 unsummarized rows; newest 12 IDs and dates.
- Repeat cycles after nine turns, summarized-row filtering, bot isolation,
  regeneration, and catch-up after direct DML.
- Current chat model and summary model token limit, independent of chat override
  and configured image model.
- Missing prompt, provider failure/retry, partial summary-write rollback, and
  database/debug logging failures.
- Original text exceeding 32767 characters, retained embeddings/recall,
  and no re-embedding from summary flags.
- Caller rollback after success/failure, including removal of diagnostic logs;
  failed chat does not summarize.
- Manual default retention of 10.

The former Claude success scenario was removed; no other automatic-summary
scenario was removed.

## Focused OpenAI coverage

- Explicit/model/fallback tokens for chat and manual summary; automatic fallback
  independently of chat override; configured/fallback image tokens.
- Raw/prefixed fixture Authorization, case-insensitive prefix preservation,
  trim, fixed JSON headers, and header clearing on each HTTP call.
- Signature aliases, unsupported/blank signatures before HTTP, and validation
  before a no-op summary. SQL NULL is blocked by the real table constraint;
  whitespace tests normalized NULL at the agent boundary.
- Context order, historical attribution, five matches plus neighbors, metadata extraction and fallback, same-bot/summarized
  filtering, ID order, escaped speaker content, and unduplicated live history.
- Long chat request/response persistence and complete summary transcript/append.
- Independent image endpoint/model/key selection, complete assistant input,
  stored/embedded image metadata, no-op and missing-embedding paths.
- Image HTTP/blank/parse/configuration failures and existing logging behavior.
- Empty/malformed/no-choices/no-message/no-content OpenAI responses plus existing
  think-block removal and whitespace cleanup.

These test orchestration and stored state, not live model quality, embedding
service compatibility, or APEX integration.

## Status and application checks

Offline checks are run for this change. Oracle compilation and fixture execution
remain pending: the user chose a repository-only run. The external caller audit
also remains pending and blocks deployment. Follow
[the tracked procedure](../deployment/README.md), then validate APEX chat,
regeneration, manual/automatic summaries, image enrichment/lookup, archive,
clear, and caller commit/rollback behavior.
