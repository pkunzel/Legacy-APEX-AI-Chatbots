# AI Chatbots Database Project Map

Oracle Database / APEX 26.1 chatbot using configurable OpenAI-compatible Chat
Completions endpoints. APEX exports and integration callers are maintained separately.

- [Current state](docs/current-state.md): source behavior and package ownership.
- [Object map](docs/object-map.md): retained objects and installation order.
- [Target state](docs/target-state.md): future work outside this refactor.
- [TODO and risks](docs/todo-and-risks.md): pending validation and POC limitations.
- [Deployment](deployment/README.md): audit, backup, package replacement, cleanup.
- [Validation](tests/README.md): source checks and isolated SQL fixtures.
- [CLOB integration](docs/clob-deployment.md): long-text boundaries and application checks.

`CB_CONVERSATION` owns persistence and automatic summary orchestration.
`CB_AGENT` owns context, generation, summaries, and image enrichment.
`CB_MEMORY` owns embedding/recall. Generation calls `CB_ADAPTER_OPENAI` directly,
with JSON/HTTP helpers in `CB_AGENT_UTIL`. No provider hierarchy or Claude adapter.

The agent now takes model IDs only. Removing former overloads is breaking:
external caller audit is pending and blocks deployment. Runtime compilation and
APEX verification are pending. Raw database credentials remain POC scaffolding.
