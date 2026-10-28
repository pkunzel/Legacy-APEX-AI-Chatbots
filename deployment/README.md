# OpenAI-only deployment

Deployment is user-owned. The external APEX/integration caller audit is **pending**;
do not replace the breaking public APIs until that audit is complete.
Oracle compilation, fixture execution, and APEX validation were not run in this
repository-only task. These scripts assume an existing CLOB installation.

## Audit and recovery preparation

1. Run offline source checks and the isolated [fixtures](../tests/README.md).
2. Use the application's exact saved owner connection and a dedicated session.
   List SQLcl MCP saved connections before choosing. On this computer `paulo_dev`
   means exactly `Oracle 26ai Paulo _dev`; never substitute SYS.
   If MCP is unavailable, use
   `C:\app\PauloKunzel\product\sqlcl-current\bin\sql.exe` explicitly:
   run `-version`, `connmgr list` under `/nolog`, then connect with
   `-s -name 'Oracle 26ai Paulo _dev'`. Do not pass saved names as usernames.
   Keep Java overrides confined to the SQLcl child process.
3. Run `preflight-openai.sql` with the verified actual owner name. It prints
   session user/current schema, model IDs/signatures/token limits, dependency and
   stored-source hit locations, jobs/programs, grants, synonyms, and object status.
   It excludes keys, URLs, source text, and job actions from the report. Privately
   inspect matching source/actions; metadata visibility is bounded by your grants.
4. Audit separately maintained APEX processes, dynamic actions, shared components,
   automation code, jobs/chains/programs, ORDS handlers, remote callers, and
   integrations. Search for `CB_AGENT` calls and removed constants, provider types,
   `CB_ADAPTER_CLAUDE`, and calls to `CB_AGENT_UTIL.make_api_request`.
   Also audit former public `CB_AGENT_UTIL.parse_system_context` and
   `gc_context_instructions`, `gc_context_global_context`,
   `gc_context_conversation_summary`, and `gc_context_retrieved_context`.
   These context details are now private; callers should use
   `build_system_context` and `flatten_system_context` for construction/rendering.
   Callers needing JSON inspection should parse their CLOB using `JSON_OBJECT_T`
   and the documented JSON keys.
   Named and positional calls both matter; text searches alone are not conclusive.
   Have the owner/DBA review callers outside the connected account's visibility.
5. Migrate former signature/URL/key/model calls to equivalent `CB_AI_MODELS`
   configurations and retained model-ID APIs. The HTTP utility now takes only URL,
   Authorization value, request CLOB. Record audit findings and remaining caller
   migrations. Missing APEX exports/access leave the audit pending.
6. Review every selectable chat model and each chatbot image model.
   Supported aliases are `OPENAI`, `OPENAI_COMPATIBLE`, `OPENAI_COMPAT` after
   trim/uppercase. Unsupported rows remain stored and are rejected at runtime.
   Do not reinterpret signatures or delete rows automatically. Update APEX
   selectors/configuration deliberately as needed.
7. Pause application, job, and integration activity for the replacement window.
   Generate a uniquely named snapshot with `snapshot-openai.sql`. It saves affected
   package/type/trigger source, object grants, and trigger enabled state.
   Review the file for complete original definitions and preserve the preflight
   report/object status. The script does not export data or APEX applications;
   back up any independently migrated caller/configuration changes separately.

From the repository root, use the real owner in place of `APP_OWNER`:

```text
@deployment/preflight-openai.sql APP_OWNER
@deployment/snapshot-openai.sql APP_OWNER "C:/your-backup-folder/openai-before-20261013.sql"
```

Use a new backup path, outside the repository. An existing path can be overwritten
by SPOOL. The saved SQL is recovery source: review it against the failure state
before restoring, especially type specifications with existing dependents.
The source checker verifies included file paths locally; compilation/object
status guards do not substitute for checking SQLcl file-read diagnostics.

## Package replacement and cleanup

Only after the audit is complete, backup verified, and activity paused:

```text
@deployment/install-openai.sql APP_OWNER AUDIT_COMPLETE BACKUP_SAVED ACTIVITY_PAUSED
@deployment/cleanup-openai.sql APP_OWNER AUDIT_COMPLETE BACKUP_SAVED ACTIVITY_PAUSED
```

These flags are user attestations, not automated proof of the external audit.
Leave the audit pending and do not invoke them while callers remain unverified.

Installation replaces utility spec/body, OpenAI adapter spec/body, then agent
spec/body, then installs the cleaned conversation body after recompiling its
specification. It recompiles the memory package and both triggers,
lists errors/status, and rejects missing or invalid retained objects.
Existing trigger enabled state is preserved by compilation. No table creation,
table-data edits, credential edits, or model-row migration is performed.
Fresh-install model-table annotation wording is not applied to existing tables.

Cleanup rechecks dependencies after package replacement. It rejects unexpected
accessible dependencies or table columns using provider types before any drops,
then rechecks each target immediately before dropping. Concrete OpenAI/Claude
types precede the base provider type; the Claude adapter is last. No FORCE is
used. Dependency errors stop cleanup. Obsolete type bodies can be invalid after
the agent constants are removed; retained objects must be valid.
Review any unexpected cross-schema invalidation rather than auto-recompiling
unrelated objects.

## Application validation and recovery

Keep activity paused until checks pass:

- Chat and regeneration return/persist complete text.
- Manual summaries keep 10; automatic summaries at 30 live rows keep 12.
  Failure preserves the reply and retries on the next successful turn.
- Context/recall retain speaker attribution and CLOB content.
- Image enrichment uses its independent model; image lookup and failure logging
  behave as before.
- Archive remains non-destructive; clear resets messages/summary independently.
- Caller rollback removes transaction work/logs; the existing APEX workflow owns commits.

DDL commits implicitly. A transaction rollback does not restore replaced packages
or dropped types. On failure, keep activity paused, inspect completed statements,
restore missing type specifications in dependency order, restore saved package
specifications/bodies and type bodies as needed, restore grants/trigger state,
recompile affected retained callers, and inspect `USER_ERRORS`/status again.
Do not blindly replay type specifications while dependent types remain.

For a fresh schema, follow [object-map installation order](../docs/object-map.md);
do not use the upgrade scripts to create tables. Both paths require Oracle/APEX
checks before use.
