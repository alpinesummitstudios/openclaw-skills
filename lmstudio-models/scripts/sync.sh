#!/usr/bin/env bash
set -euo pipefail

OPENCLAW_CONFIG="${OPENCLAW_CONFIG:-$HOME/.openclaw/openclaw.json}"
DRY_RUN=false
LOADED_ONLY=false
NO_RESTART=false
HOST=""

for arg in "$@"; do
  case "$arg" in
    --dry-run)      DRY_RUN=true ;;
    --loaded-only)  LOADED_ONLY=true ;;
    --no-restart)   NO_RESTART=true ;;
    --host=*)       HOST="${arg#--host=}" ;;
    -h|--help)
      echo "Usage: sync.sh [--dry-run] [--loaded-only] [--no-restart] [--host=URL]"
      echo "  --dry-run      Show what would change without writing"
      echo "  --loaded-only  Only include currently loaded models"
      echo "  --no-restart   Skip gateway restart after sync"
      echo "  --host=URL     LM Studio base URL (default: from openclaw.json)"
      exit 0
      ;;
    *) echo "Unknown option: $arg" >&2; exit 1 ;;
  esac
done

for cmd in curl jq; do
  command -v "$cmd" >/dev/null 2>&1 || { echo "Error: $cmd is required but not installed." >&2; exit 1; }
done

[ -f "$OPENCLAW_CONFIG" ] || { echo "Error: $OPENCLAW_CONFIG not found." >&2; exit 1; }

if [ -z "$HOST" ]; then
  HOST=$(jq -r '.models.providers.lmstudio.baseUrl // empty' "$OPENCLAW_CONFIG" | sed 's|/v1$||')
fi
[ -n "$HOST" ] || { echo "Error: no LM Studio host found. Use --host=URL or configure models.providers.lmstudio.baseUrl." >&2; exit 1; }

API_URL="${HOST}/api/v0/models"

echo "Fetching models from LM Studio at $HOST ..."
raw=$(curl -sf "$API_URL") || { echo "Error: failed to fetch models from $API_URL (is LM Studio running?)" >&2; exit 1; }

state_filter='true'
if $LOADED_ONLY; then
  state_filter='.state == "loaded"'
fi

models=$(echo "$raw" | jq --arg sf "$state_filter" '
  [
    .data[]
    | select(.type != "embeddings")
    | select(if $sf == "true" then true else .state == "loaded" end)
    | {
        id: .id,
        name: (
          if (.id | split("/") | last | test("\\(local\\)$")) then (.id | split("/") | last)
          else ((.id | split("/") | last) + " (local)")
          end
        ),
        contextWindow: .max_context_length,
        input: (
          if .type == "vlm" then ["text", "image"]
          else ["text"]
          end
        ),
        reasoning: ((.capabilities // []) | index("tool_use") != null),
        cost: { cacheRead: 0, cacheWrite: 0, input: 0, output: 0 }
      }
  ]
')

new_count=$(echo "$models" | jq 'length')
echo "Found $new_count models on LM Studio."

existing_models=$(jq '.models.providers.lmstudio.models // []' "$OPENCLAW_CONFIG")
existing_count=$(echo "$existing_models" | jq 'length')

merged=$(jq -n --argjson existing "$existing_models" --argjson incoming "$models" '
  ($existing | map({(.id): .}) | add // {}) as $emap |
  ($incoming | map({(.id): .}) | add // {}) as $imap |
  ($emap + $imap) | to_entries | map(.value)
')

merged_count=$(echo "$merged" | jq 'length')
added=$((merged_count - existing_count))

echo "Existing models: $existing_count"
echo "After merge:     $merged_count (${added} new)"

if $DRY_RUN; then
  echo ""
  echo "--- Dry run: merged model list ---"
  echo "$merged" | jq '.[] | {id, name, contextWindow}'
  echo ""
  echo "No changes written (--dry-run)."
  exit 0
fi

tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT

jq --argjson models "$merged" '
  .models.providers.lmstudio.models = $models
  | (.agents.defaults.models // {}) as $existing
  | ([$models[].id] | map({("lmstudio/" + .): {}}) | add // {}) as $lms_entries
  | .agents.defaults.models = ($existing + $lms_entries)
' "$OPENCLAW_CONFIG" > "$tmp"

mv "$tmp" "$OPENCLAW_CONFIG"
echo "Updated $OPENCLAW_CONFIG with $merged_count lmstudio models."

if ! $NO_RESTART && command -v openclaw >/dev/null 2>&1; then
  echo "Restarting openclaw gateway..."
  openclaw gateway restart && echo "Gateway restarted." || echo "Warning: gateway restart failed." >&2
fi
