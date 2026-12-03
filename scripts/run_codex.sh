#!/usr/bin/env bash
set -euo pipefail

MODEL="gpt-6.2-astra"
REASONING_EFFORT="ultra"

usage() {
  cat <<'EOF'
Usage: run_codex.sh --mode <search|code> [OPTIONS] [PROMPT | -]

Delegate web search or coding tasks to Codex CLI using:
  model:            gpt-6.2-astra
  reasoning effort: ultra
  execution mode:   --dangerously-bypass-approvals-and-sandbox (default)

Required:
  --mode <search|code>    search: live web research with full unsandboxed host/network
                                  access (can read paths outside workspace/sandbox;
                                  defaults to a disposable scratch cwd unless -C is set)
                          code:   unsandboxed coding mode in target workspace (-C or $PWD)
                                  with full access to files/tools outside the sandbox
                                  and live web access unless --no-web is passed

Options:
  -C, --cwd <dir>         Working directory (code mode defaults to $PWD; search mode
                          defaults to a disposable scratch dir unless -C is given)
  --add-dir <dir>         Additional reference/working directory (repeatable)
  -f, --prompt-file <p>   Read prompt text from file
  -o, --output <file>     Save Codex final message to file (also prints to stdout)
  --no-web                Disable live web search
  --dangerous             Explicitly enable --dangerously-bypass-approvals-and-sandbox
                          (default)
  --sandboxed             Opt back into Codex sandbox (-s workspace-write / read-only)
                          instead of --dangerously-bypass-approvals-and-sandbox
  --ephemeral             Do not persist Codex session files (may disable ultra
                          automatic subagent delegation)
  -v, --verbose           Stream full Codex logs to stderr
  -h, --help              Show this help message

Prompt input:
  Pass PROMPT as the final positional argument, pass '-' to read stdin,
  use --prompt-file <path>, or pipe prompt via stdin.

Examples:
  run_codex.sh --mode search "Find the latest vLLM release version with source URL"
  run_codex.sh --mode code -C /path/to/repo "Fix the failing unit tests in tests/test_api.py"
EOF
}

resolve_codex() {
  if command -v codex >/dev/null 2>&1; then
    command -v codex
    return 0
  fi
  if [[ -x "$HOME/.hermes/node/bin/codex" ]]; then
    echo "$HOME/.hermes/node/bin/codex"
    return 0
  fi
  echo "Error: codex binary not found on PATH or at $HOME/.hermes/node/bin/codex" >&2
  return 1
}

MODE=""
WORKDIR=""
PROMPT_FILE=""
OUTPUT_FILE=""
ENABLE_WEB=1
DANGEROUS=1
EPHEMERAL=0
VERBOSE=0
ADD_DIRS=()
POSITIONAL=()

while [[ $# -gt 0 ]]; do
  case "$1" in
    --mode)
      [[ $# -ge 2 ]] || { echo "Error: --mode requires an argument" >&2; exit 2; }
      MODE="$2"
      shift 2
      ;;
    -C|--cwd)
      [[ $# -ge 2 ]] || { echo "Error: $1 requires a directory" >&2; exit 2; }
      WORKDIR="$2"
      shift 2
      ;;
    --add-dir)
      [[ $# -ge 2 ]] || { echo "Error: --add-dir requires a directory" >&2; exit 2; }
      ADD_DIRS+=("$2")
      shift 2
      ;;
    -f|--prompt-file)
      [[ $# -ge 2 ]] || { echo "Error: $1 requires a file path" >&2; exit 2; }
      PROMPT_FILE="$2"
      shift 2
      ;;
    -o|--output)
      [[ $# -ge 2 ]] || { echo "Error: $1 requires a file path" >&2; exit 2; }
      OUTPUT_FILE="$2"
      shift 2
      ;;
    --no-web)
      ENABLE_WEB=0
      shift
      ;;
    --dangerous)
      DANGEROUS=1
      shift
      ;;
    --sandboxed)
      DANGEROUS=0
      shift
      ;;
    --ephemeral)
      EPHEMERAL=1
      shift
      ;;
    -v|--verbose)
      VERBOSE=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    --)
      shift
      POSITIONAL+=("$@")
      break
      ;;
    -)
      POSITIONAL+=("-")
      shift
      ;;
    -*)
      echo "Error: unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
    *)
      POSITIONAL+=("$1")
      shift
      ;;
  esac
done

if [[ -z "$MODE" ]]; then
  echo "Error: --mode <search|code> is required" >&2
  usage >&2
  exit 2
fi

if [[ "$MODE" != "search" && "$MODE" != "code" ]]; then
  echo "Error: invalid --mode '$MODE' (expected 'search' or 'code')" >&2
  exit 2
fi

REF_DIR="$WORKDIR"
if [[ -z "$WORKDIR" ]]; then
  WORKDIR="$PWD"
fi

if [[ ! -d "$WORKDIR" ]]; then
  echo "Error: working directory does not exist: $WORKDIR" >&2
  exit 2
fi

PROMPT=""
if [[ -n "$PROMPT_FILE" ]]; then
  if [[ ! -r "$PROMPT_FILE" ]]; then
    echo "Error: prompt file not readable: $PROMPT_FILE" >&2
    exit 2
  fi
  PROMPT="$(cat "$PROMPT_FILE")"
elif [[ ${#POSITIONAL[@]} -gt 0 ]]; then
  if [[ ${#POSITIONAL[@]} -eq 1 && "${POSITIONAL[0]}" == "-" ]]; then
    PROMPT="$(cat)"
  else
    PROMPT="${POSITIONAL[*]}"
  fi
elif [[ ! -t 0 ]]; then
  PROMPT="$(cat)"
fi

if [[ -z "${PROMPT//[[:space:]]/}" ]]; then
  echo "Error: prompt is empty. Provide a prompt argument, --prompt-file, or stdin." >&2
  usage >&2
  exit 2
fi

CODEX_BIN="$(resolve_codex)"

TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/codex-astra.XXXXXX")"
trap 'rm -rf "$TMP_DIR"' EXIT

OUT_PATH="$TMP_DIR/last_message.txt"
LOG_PATH="$TMP_DIR/codex.log"

WEB_SETTING="live"
NETWORK_ACCESS="true"
if [[ "$ENABLE_WEB" -eq 0 ]]; then
  WEB_SETTING="disabled"
  NETWORK_ACCESS="false"
fi

EXEC_CWD="$WORKDIR"
SANDBOX="workspace-write"
FINAL_PROMPT="$PROMPT"

if [[ "$MODE" == "search" ]]; then
  if [[ "$DANGEROUS" -eq 1 ]]; then
    if [[ -z "$REF_DIR" ]]; then
      SEARCH_DIR="$TMP_DIR/search-scratch"
      mkdir -p "$SEARCH_DIR"
      EXEC_CWD="$SEARCH_DIR"
      FINAL_PROMPT=$'Context: You are running in web-research mode with --dangerously-bypass-approvals-and-sandbox (no sandbox restrictions). You may read local files outside this temporary directory (including '"$PWD"$' or other referenced paths) if helpful, but do NOT modify user project files unless explicitly instructed.\nUse live web access (built-in web_search and/or shell curl/python HTTPS requests) to verify claims and cite direct URLs.\n\n'"$PROMPT"
    else
      EXEC_CWD="$REF_DIR"
      FINAL_PROMPT=$'Context: You are running in web-research mode with --dangerously-bypass-approvals-and-sandbox (no sandbox restrictions) rooted at '"$REF_DIR"$'. You may read local files inside or outside the workspace if helpful, but do NOT modify user project files unless explicitly instructed.\nUse live web access (built-in web_search and/or shell curl/python HTTPS requests) to verify claims and cite direct URLs.\n\n'"$PROMPT"
    fi
  else
    if [[ "$ENABLE_WEB" -eq 1 ]]; then
      SEARCH_DIR="$TMP_DIR/search-scratch"
      mkdir -p "$SEARCH_DIR"
      EXEC_CWD="$SEARCH_DIR"
      SANDBOX="workspace-write"
      if [[ -n "$REF_DIR" ]]; then
        FINAL_PROMPT=$'Context: You are running in web-research mode inside an isolated temporary directory; do not modify user project files. Reference workspace (read-only): '"$REF_DIR"$'\nUse live web access (built-in web_search if available, otherwise shell curl/python HTTPS requests) to verify claims and cite direct URLs.\n\n'"$PROMPT"
      else
        FINAL_PROMPT=$'Context: You are running in web-research mode inside an isolated temporary directory; do not modify user project files.\nUse live web access (built-in web_search if available, otherwise shell curl/python HTTPS requests) to verify claims and cite direct URLs.\n\n'"$PROMPT"
      fi
    else
      SANDBOX="read-only"
    fi
  fi
fi

CMD=("$CODEX_BIN")
if [[ "$ENABLE_WEB" -eq 1 ]]; then
  CMD+=(--search)
fi

CMD+=(
  exec
  --skip-git-repo-check
  -C "$EXEC_CWD"
)

if [[ "$DANGEROUS" -eq 1 ]]; then
  SANDBOX_LABEL="dangerously-bypass-approvals-and-sandbox"
  CMD+=(--dangerously-bypass-approvals-and-sandbox)
else
  SANDBOX_LABEL="$SANDBOX"
  CMD+=(
    -s "$SANDBOX"
    -c "sandbox_workspace_write.network_access=$NETWORK_ACCESS"
  )
fi

CMD+=(
  -m "$MODEL"
  -c "model_reasoning_effort=\"$REASONING_EFFORT\""
  -c "web_search=\"$WEB_SETTING\""
  -o "$OUT_PATH"
)

if [[ "$EPHEMERAL" -eq 1 ]]; then
  CMD+=(--ephemeral)
fi

if [[ ${#ADD_DIRS[@]} -gt 0 ]]; then
  for extra_dir in "${ADD_DIRS[@]}"; do
    if [[ ! -d "$extra_dir" ]]; then
      echo "Error: --add-dir does not exist: $extra_dir" >&2
      exit 2
    fi
    CMD+=(--add-dir "$extra_dir")
  done
fi

CMD+=(-)

printf '[codex-astra] Invoking Codex CLI | mode=%s | model=%s | reasoning_effort=%s | sandbox=%s | cwd=%s\n' \
  "$MODE" "$MODEL" "$REASONING_EFFORT" "$SANDBOX_LABEL" "$EXEC_CWD" >&2

set +e
if [[ "$VERBOSE" -eq 1 ]]; then
  printf '%s' "$FINAL_PROMPT" | "${CMD[@]}" >&2
  EXIT_CODE=$?
else
  printf '%s' "$FINAL_PROMPT" | "${CMD[@]}" >"$LOG_PATH" 2>&1
  EXIT_CODE=$?
fi
set -e

if [[ "$EXIT_CODE" -ne 0 ]]; then
  echo "Error: codex exec failed (exit code $EXIT_CODE)" >&2
  if [[ "$VERBOSE" -eq 0 && -s "$LOG_PATH" ]]; then
    tail -n 80 "$LOG_PATH" >&2
  fi
  exit "$EXIT_CODE"
fi

if [[ ! -s "$OUT_PATH" ]]; then
  echo "Error: codex exec exited 0 but produced an empty final message." >&2
  if [[ "$VERBOSE" -eq 0 && -s "$LOG_PATH" ]]; then
    tail -n 80 "$LOG_PATH" >&2
  fi
  exit 1
fi

if [[ -n "$OUTPUT_FILE" ]]; then
  mkdir -p "$(dirname "$OUTPUT_FILE")"
  cp "$OUT_PATH" "$OUTPUT_FILE"
fi

cat "$OUT_PATH"
if [[ "$(tail -c 1 "$OUT_PATH" | wc -l)" -eq 0 ]]; then
  printf '\n'
fi
