# gemini-drives-codex

An [Antigravity](https://github.com/google) / Gemini CLI skill (`codex-astra`) that lets Gemini drive a local [Codex CLI](https://github.com/openai/codex) (`gpt-6.2-astra` with `model_reasoning_effort="ultra"`) for web research and code authoring, refactoring, debugging, and testing.

用 Gemini / Antigravity 驾驭本地 Codex CLI（默认 `gpt-6.2-astra` + `ultra` 推理强度）的 Skill：由 Gemini 负责任务规划、代码库审阅与多轮协同，将联网调研与代码修改/重构任务统一路由给本地 Codex CLI 执行。

## Contents

- [`SKILL.md`](./SKILL.md) — Skill specification, routing rules (`--mode search` / `--mode code`), pre-call announcement rules, and verification guardrails.
- [`scripts/run_codex.sh`](./scripts/run_codex.sh) — Wrapper script around `codex exec` supporting search/code modes, custom working directories (`-C`), extra directories (`--add-dir`), `--no-web`, `--sandboxed`, and verbose logging (`-v`).

## Installation

Clone directly into your Antigravity / Gemini skills directory:

```bash
git clone https://github.com/Kurumi5210/gemini-drives-codex.git ~/.gemini/config/skills/codex-astra
```

(Or via SSH: `git clone git@github.com:Kurumi5210/gemini-drives-codex.git ~/.gemini/config/skills/codex-astra`)

Make sure `codex` CLI is installed and available on `PATH` (or at `$HOME/.hermes/node/bin/codex`).

## Usage

Once installed in `~/.gemini/config/skills/codex-astra`, Antigravity / Gemini automatically discovers `SKILL.md` and routes web search and coding requests through `scripts/run_codex.sh`.

You can also invoke the wrapper directly:

```bash
# Live web search / online documentation lookup
~/.gemini/config/skills/codex-astra/scripts/run_codex.sh \
  --mode search \
  "Find the latest PyTorch release version with source URL"

# Code editing / refactoring in a target repository
~/.gemini/config/skills/codex-astra/scripts/run_codex.sh \
  --mode code \
  -C /path/to/repo \
  "Refactor foo.py and run pytest"

# Run in sandboxed mode instead of default unsandboxed dangerous mode
~/.gemini/config/skills/codex-astra/scripts/run_codex.sh \
  --mode code \
  --sandboxed \
  -C /path/to/repo \
  "Fix unit tests in tests/test_api.py"
```

Run `./scripts/run_codex.sh --help` for all options.

## Security Note

By default, `run_codex.sh` invokes Codex with `--dangerously-bypass-approvals-and-sandbox` so it can access host Python/conda/CUDA toolchains and paths outside the workspace. Pass `--sandboxed` whenever you prefer Codex's sandboxed `workspace-write` / `read-only` execution.
