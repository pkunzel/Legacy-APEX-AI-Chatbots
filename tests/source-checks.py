"""Offline architecture and installation checks; does not compile Oracle PL/SQL."""
from pathlib import Path
import re
import subprocess

ROOT = Path(__file__).resolve().parents[1]
checks = 0


def check(condition, description):
    global checks
    if not condition:
        raise AssertionError(description)
    checks += 1


def read(path):
    return (ROOT / path).read_text(encoding="utf-8")


def code(text):
    """Mask comments and quoted values, preserving offsets and line breaks."""
    pattern = r"/\*.*?\*/|--[^\n]*|'(?:''|[^'])*'|\"(?:\"\"|[^\"])*\""
    return re.sub(pattern, lambda m: re.sub(r"[^\n]", " ", m[0]), text, flags=re.S)


def declarations(text, member):
    return re.findall(
        rf"\b(?:function|procedure)\s+{member}\s*\((.*?)\)\s*(return\s+\w+)?",
        re.sub(r"/\*.*?\*/|--[^\n]*", "", text, flags=re.S),
        flags=re.I | re.S,
    )


def normalize(text):
    return re.sub(r"\s+", " ", text).strip().lower()


def main():
    agent_spec = read("database objects/packages/cb_agent.sql")
    agent = read("database objects/package bodies/cb_agent.plb")
    util_spec = read("database objects/packages/cb_agent_util.sql")
    util = read("database objects/package bodies/cb_agent_util.plb")
    adapter = read("database objects/package bodies/cb_adapter_openai.plb")
    baseline = subprocess.run(
        ["git", "show", "HEAD:database objects/packages/cb_agent.sql"],
        cwd=ROOT, check=True, capture_output=True, encoding="utf-8",
    ).stdout

    for member in ("get_text_response", "create_summary", "populate_latest_image_definition"):
        spec = declarations(agent_spec, member)
        body = declarations(agent, member)
        original = declarations(baseline, member)
        original = [d for d in original if "p_model_id" in d[0] or member.startswith("populate")]
        check(len(spec) == len(body) == len(original) == 1, f"One retained {member} entry point")
        check(tuple(map(normalize, spec[0])) == tuple(map(normalize, body[0])),
              f"{member} specification/body agreement")
        check(tuple(map(normalize, spec[0])) == tuple(map(normalize, original[0])),
              f"{member} retains parameter names, types, defaults and return")

    obsolete = (
        "cb_adapter_claude", "cb_provider_t", "cb_openai_provider_t", "cb_claude_provider_t",
        "gc_signature_anthropic", "gc_claude_max_tokens",
    )
    db_files = list((ROOT / "database objects").rglob("*.sql")) + list(
        (ROOT / "database objects").rglob("*.plb")
    )
    for path in db_files:
        text = path.read_text(encoding="utf-8")
        check(not any(name in text.lower() for name in obsolete), f"No obsolete reference: {path.name}")
        for tag in ("@file", "@description", "@module", "@dependencies", "@notes"):
            check(tag in text[:1500], f"{path.name} header {tag}")
        if path.name != "cb_conversation.plb":
            check(not re.search(r"\b(commit|rollback|autonomous_transaction)\b", code(text), re.I),
                  f"{path.name} caller transaction ownership")
        if path.suffix == ".plb" or "packages" in str(path):
            check(not re.search(r"\b(in\s+out|out)\s+(?:varchar2|number|clob|json_object_t)\b",
                                code(text), re.I), f"No output-parameter API: {path.name}")

    check(agent.lower().count("cb_adapter_openai.get_text_response(") == 1,
          "One private adapter request boundary")
    check(len(re.findall(r":=\s*request_openai\(", agent, re.I)) == 4,
          "Chat, metadata, summary, and image share the request helper")
    check("request_openai" not in agent_spec, "Request helper remains private")
    check("normalize_signature_type(l_config.get_string('signature_type'))" in agent,
          "Validate model signature while loading configuration")
    check("elsif" not in agent[agent.index("function normalize_signature_type"):
                                agent.index("end normalize_signature_type")],
          "No alternate signature branch")
    check("upper(trim(p_signature_type))" in agent and "'OPENAI_COMPAT'" in agent,
          "Trimmed, case-insensitive signature aliases")
    check("'Bearer ' || l_api_key" in agent and "'^Bearer[[:space:]]+'" in agent,
          "Retained Authorization formatting")
    check("nvl(p_max_tokens," in agent and
          "nvl(p_config.get_number('max_tokens'), gc_openai_max_tokens)" in agent,
          "Override, model, fallback token precedence")
    check("gc_openai_max_tokens constant number := 10000;" in agent_spec, "OpenAI fallback 10000")
    for text in (util, util_spec):
        decl = declarations(text, "make_api_request")
        check(len(decl) == 1 and re.findall(r"\b(p_\w+)\s+in\b", decl[0][0], re.I) ==
              ["p_url", "p_api_key", "p_clob_request"],
              "HTTP helper has exactly the three retained arguments")
    check("'Authorization'" in util and "'Content-Type'" in util and
          "clear_request_headers" in util, "Fixed HTTP headers and clearing")
    check("p_provider_name" not in util and "p_extra_header" not in util and
          "p_api_key_header_name" not in util, "No header dispatch parameters")
    check("l_status_code >= 400" in util and "format_error_message(" in util,
          "HTTP status checks and bounded exceptions retained")
    check("p_provider_name" not in adapter and "p_api_key_header_name" not in adapter,
          "Adapter calls reduced HTTP API")
    check("get_clob('content')" in adapter and "'<think>.*?</think>'" in adapter,
          "CLOB parsing and think-block cleanup retained")
    helper = agent[agent.index("function request_openai"):agent.index("end request_openai")]
    check(not re.search(r"\b(insert|update|delete|commit|rollback)\b", code(helper), re.I),
          "Request helper performs no conversation DML")
    check(not re.search(r"apex_debug\.\w+\([^;]*api_key", agent + util + adapter, re.I | re.S),
          "No credential debug statements")

    memory = read("database objects/package bodies/cb_memory.plb")
    trigger = read("database objects/triggers/cb_chatbot_conversations_biu.sql")
    check("gc_recall_message_count constant pls_integer := 5;" in util_spec, "Default five hits")
    for token in ("lag(id)", "lead(id)", "fetch first p_max_messages rows only",
                  "c.is_summarized = 'Y'", "c.chatbot_id = p_bot_id", "order by c.id"):
        check(token in memory, f"Neighbor expansion: {token}")
    check("updating('MESSAGE_METADATA')" in trigger and "chr(10) || :new.message_metadata" in trigger,
          "Re-embed when references change")
    check("message_metadata is json strict" in read("database objects/tables/cb_chatbot_conversations.sql"),
          "Constrain stored JSON")
    for path in (
        "database objects/triggers/cb_chatbot_images_biu.sql",
    ):
        prior = subprocess.run(["git", "show", f"HEAD:{path}"], cwd=ROOT, check=True,
                               capture_output=True, encoding="utf-8").stdout
        check(read(path) == prior, f"Preserved {path}")

    conversation = read("database objects/package bodies/cb_conversation.plb")
    check(conversation.count("cb_agent.extract_message_metadata(") == 2,
          "Extract metadata for user and assistant inserts")
    original_conversation = subprocess.run(
        ["git", "show", "HEAD:database objects/package bodies/cb_conversation.plb"],
        cwd=ROOT, check=True, capture_output=True, encoding="utf-8",
    ).stdout
    for member in (
        "validate_chatbot", "clear_live_conversation", "is_nonblank",
        "get_latest_user_message_id", "summarize_if_needed",
        "get_current_image_blob", "archive_chat", "clear_conversation",
    ):
        pattern = rf"   (?:function|procedure) {member}\s*\(.*?   end {member};"
        before = re.search(pattern, original_conversation, re.S)
        after = re.search(pattern, conversation, re.S)
        check(before is not None and after is not None and before[0] == after[0],
              f"Preserved conversation behavior: {member}")

    submit = conversation[conversation.index("   procedure submit_turn ("):conversation.index("   end submit_turn;")]
    for token in ("validate_chatbot(p_chatbot_id)", "if is_nonblank(p_user_message)",
                  "returning id into l_user_message_id", "get_latest_user_message_id(",
                  "generate_and_store_reply(", "summarize_if_needed("):
        check(token in submit, f"Turn lifecycle: {token}")

    # A private routine must have a caller beyond its declaration and END name.
    for path in (ROOT / "database objects/package bodies").glob("*.plb"):
        body_code = code(path.read_text(encoding="utf-8"))
        public_code = code(read(f"database objects/packages/{path.stem}.sql"))
        public_names = set(re.findall(r"\b(?:function|procedure)\s+(\w+)", public_code, re.I))
        for name in re.findall(r"\b(?:function|procedure)\s+(\w+)", body_code, re.I):
            if name not in public_names:
                check(len(re.findall(rf"\b{name}\b", body_code, re.I)) >= 3,
                      f"Private routine has a caller: {path.name}.{name}")
    # Internal context details must not become an external package dependency.
    for name in ("parse_system_context", "gc_context_instructions", "gc_context_global_context",
                 "gc_context_conversation_summary", "gc_context_retrieved_context"):
        check(name not in code(util_spec), f"Context detail remains private: {name}")
        external_callers = [path.name for path in db_files if path.name != "cb_agent_util.plb"
                           and re.search(rf"\bcb_agent_util\s*\.\s*{name}\b",
                                         code(path.read_text(encoding="utf-8")), re.I)]
        check(not external_callers, f"No external caller of private context detail: {name}")

    fixture = read("tests/install-auto-summary-fixture.sql")
    check(not any(name in fixture.lower() for name in obsolete), "Installer has no obsolete entries")
    check("l_object_count <> 0" in fixture and "CB_AUTO_SUMMARY_TEST" in fixture,
          "Empty disposable fixture installer guard")
    auto = read("tests/auto-summary-validation.sql")
    original_auto = subprocess.run(["git", "show", "HEAD:tests/auto-summary-validation.sql"],
                                  cwd=ROOT, check=True, capture_output=True, encoding="utf-8").stdout
    old_passes = re.findall(r"dbms_output.put_line\('PASS ([^']+)'", original_auto)
    old_passes = [label for label in old_passes if label != "Claude adapter"]
    for label in old_passes:
        check(f"dbms_output.put_line('PASS {label}'" in auto, f"Automatic regression retained: {label}")
    for path in (ROOT / "tests").rglob("*.sql"):
        for columns in re.findall(r"insert\s+into\s+cb_chatbots\s*\((.*?)\)",
                                  path.read_text(encoding="utf-8"), re.I | re.S):
            check("image_llm_model_id" in columns.lower(), f"Required chatbot image model: {path.name}")
    for path in db_files + list((ROOT / "tests").rglob("*.sql")) + list(
        (ROOT / "deployment").glob("*.sql")
    ):
        raw = path.read_text(encoding="utf-8")
        depth = 0
        valid_prefix = True
        for character in code(raw):
            depth += (character == "(") - (character == ")")
            valid_prefix = valid_prefix and depth >= 0
        check(depth == 0 and valid_prefix, f"Balanced parentheses: {path.name}")
        for include in re.findall(r'^\s*@@(?:"([^"]+)"|([^\s]+))', raw, re.M):
            target = next(part for part in include if part)
            check((path.parent / target).is_file(), f"Installation include exists: {path.name}: {target}")

    cleanup = read("deployment/cleanup-openai.sql")
    order = [cleanup.index(f"drop_checked('TYPE', '{name}')") for name in
             ("CB_OPENAI_PROVIDER_T", "CB_CLAUDE_PROVIDER_T", "CB_PROVIDER_T")]
    check(order == sorted(order), "Concrete types dropped before base")
    check(not re.search(r"\bforce\b", code(cleanup), re.I), "No FORCE DDL")
    check("all_dependencies" in cleanup and "all_tab_columns" in cleanup,
          "Cleanup guards dependencies and stored type columns")
    for name in ("install-openai.sql", "cleanup-openai.sql"):
        text = read(f"deployment/{name}")
        check(all(token in text for token in ("AUDIT_COMPLETE", "BACKUP_SAVED", "ACTIVITY_PAUSED")),
              f"Explicit audit/backup/maintenance gates: {name}")
        check("set define on\n@@check-owner.sql &1" in text, f"Owner argument substitution enabled: {name}")

    for path in [ROOT / "README.md", ROOT / "PROJECT_MAP.md"] + list(
        (ROOT / "docs").glob("*.md")
    ) + [ROOT / "tests/README.md", ROOT / "deployment/README.md"]:
        for destination in re.findall(r"\[[^\]]+\]\(([^)]+)\)", path.read_text(encoding="utf-8")):
            if "://" not in destination and not destination.startswith("#"):
                check((path.parent / destination.split("#")[0].replace("%20", " ")).exists(),
                      f"Documentation link exists: {path.name}: {destination}")
    print(f"PASS {checks} offline checks. Oracle compilation and SQL execution remain pending.")


if __name__ == "__main__":
    main()
