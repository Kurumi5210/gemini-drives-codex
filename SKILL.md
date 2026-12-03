---
name: codex-astra
description: >-
  Delegates all web search / online research tasks and all code writing, editing,
  refactoring, script generation, debugging, and test implementation tasks to the
  local Codex CLI running GPT-6.2-Astra Ultra (model gpt-6.2-astra with
  model_reasoning_effort="ultra") in unsandboxed dangerous mode
  (--dangerously-bypass-approvals-and-sandbox) with full access to files, tools,
  and network resources outside the sandbox. Use whenever a request requires
  searching the web, looking up live online documentation/versions/facts, or
  writing/modifying source code or scripts. Do not use for pure local file
  reading/summarization, read-only shell inspection (e.g., ls, git status), or
  non-code prose Q&A that needs neither web search nor code edits.
---

# Codex Astra Ultra Delegation Skill (Dangerous / Unsandboxed Mode)

Route **web search** and **code authoring/modification** tasks to the local Codex CLI using:
- **Model**: `gpt-6.2-astra`
- **Reasoning effort**: `ultra` (`model_reasoning_effort="ultra"`)
- **Execution mode**: `--dangerously-bypass-approvals-and-sandbox` (no approval prompts, no sandbox restrictions — can freely access files, tools, environments, and network resources **outside the sandbox**)

Invoke Codex through [run_codex.sh](./scripts/run_codex.sh).

## Routing Rules

| Task Category | Action | Script Mode | Sandbox & Access |
| :--- | :--- | :--- | :--- |
| Web search, online docs, release notes, news, fact-checking | Delegate to Codex instead of built-in `search_web` | `--mode search` | `--dangerously-bypass-approvals-and-sandbox` + live web access; can read files outside the workspace/sandbox while defaulting cwd to a scratch dir (unless `-C` is set) |
| Writing new code/scripts, editing source files, bug fixes, refactors, adding tests | Delegate code edits to Codex instead of hand-editing code directly | `--mode code` | `--dangerously-bypass-approvals-and-sandbox` rooted at `-C` (or `$PWD`) + full outside-sandbox file/tool/env access + live web access (add `--no-web` if offline) |
| Pure local reading, `git diff`/`status`, running quick checks, non-code discussion | Handle directly without invoking Codex | N/A | N/A |

## Invoking the Helper Script

Script path: `~/.gemini/config/skills/codex-astra/scripts/run_codex.sh` (run with `--help` for all options).

### Mandatory Pre-Call Announcement

**Before every Codex invocation** (every call to `run_codex.sh` or `codex`), explicitly inform the user in a brief visible message:
- **Model**: `gpt-6.2-astra`
- **Reasoning effort**: `ultra`
- **Mode**: `search` or `code`
- **Execution mode**: `dangerously-bypass-approvals-and-sandbox` (unsandboxed, full outside-sandbox access)

Example (adapt to the user's language):
> 正在调用 Codex CLI（模式：`search` / `code`，模型：`gpt-6.2-astra`，推理强度：`ultra`，执行模式：`dangerously-bypass-approvals-and-sandbox`）……

> **Timing note:** `gpt-6.2-astra` with `ultra` reasoning (which includes automatic task delegation) commonly takes **30–180+ seconds**, and longer for multi-file refactors. Always run via `run_command` with `WaitMsBeforeAsync: 10000` and `NotificationTimeoutSeconds: 300` (or `600` for large refactors). Do not poll in a loop; wait for completion notification.

### 1. Web Search Mode (`--mode search`)

Use `--mode search` for any online research. By default it runs Codex with `--dangerously-bypass-approvals-and-sandbox` and live web enabled (`--search` + `web_search="live"`), so Codex can use native web search, direct `curl`/Python HTTPS requests, and read any local or outside-sandbox files referenced in the prompt while avoiding unwanted edits to project files. Pass `-C <workspace_dir>` if you want Codex's working directory set directly to a project folder:

```bash
~/.gemini/config/skills/codex-astra/scripts/run_codex.sh \
  --mode search \
  <<'EOF'
Search the web for: <clear research question>

Requirements:
- Verify live online sources and cite direct source URLs for every key claim.
- Include publication dates or release versions where applicable.
- Keep the answer concise, factual, and structured.
EOF
```

### 2. Code Writing Mode (`--mode code`)

Use `--mode code` with `-C <target_dir>` (defaults to `$PWD`). Because `--dangerously-bypass-approvals-and-sandbox` is enabled by default, Codex can freely read/write files outside `-C`, use host Python/conda/CUDA/system toolchains, and access outside-sandbox paths mentioned in the prompt (repeatable `--add-dir <extra_dir>` is also supported to highlight extra directories):

```bash
~/.gemini/config/skills/codex-astra/scripts/run_codex.sh \
  --mode code \
  -C "<workspace_dir>" \
  <<'EOF'
Task: <exact coding goal>

Target files / scope:
- <file paths or directories to inspect/edit, including any paths outside the workspace>

Requirements & constraints:
- <behavioral requirements, style/compatibility constraints, non-goals>

Verification:
- Run <test/lint/build command> and fix any failures.
- Return a concise summary listing modified/created files and verification output.
EOF
```

Optional flags:
- `--no-web`: disable live web search (`web_search="disabled"`).
- `--sandboxed`: opt back into sandboxed mode (`-s workspace-write` / `read-only`) for a single run if explicitly requested.
- `-o <file>`: also save Codex's final message to a file.
- `-v`: stream Codex's stderr progress/logs for debugging failures.
- `--ephemeral`: avoid saving rollout files (note: may break `ultra` automatic subagent delegation; omit by default).

## Post-Execution Verification

1. **After `--mode search`**:
   - Confirm that the returned answer verified live online sources and includes direct URLs.
   - Synthesize and present the answer concisely with citations.
2. **After `--mode code`**:
   - Inspect changed files directly (`git status` / `git diff` in git repos, or read modified files).
   - Run or verify the relevant test/build/lint commands yourself if needed.
   - Report modified files (as clickable links) and verification results clearly.

## Guardrails

- Always announce the exact model (`gpt-6.2-astra`), reasoning effort (`ultra`), mode (`search`/`code`), and dangerous execution mode immediately before every Codex call.
- Because `--dangerously-bypass-approvals-and-sandbox` runs without sandboxing or approval prompts, keep prompts explicit about target scope (especially which files/directories may or may not be modified).
- In `--mode search`, keep user project files unmodified unless the user explicitly asks for changes.
- If `run_codex.sh` exits non-zero, check the stderr tail (or re-run with `-v`) and report the exact failure rather than silently bypassing Codex.
