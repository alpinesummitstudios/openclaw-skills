#!/usr/bin/env bash
set -euo pipefail

OPENCLAW_CONFIG="${OPENCLAW_CONFIG:-$HOME/.openclaw/openclaw.json}"
API_URL="https://openrouter.ai/api/v1/models"
DRY_RUN=false
TEXT_ONLY=false
NO_RESTART=false

for arg in "$@"; do
  case "$arg" in
    --dry-run)  DRY_RUN=true ;;
    --text-only) TEXT_ONLY=true ;;
    --no-restart) NO_RESTART=true ;;
    -h|--help)
      echo "Usage: sync.sh [--dry-run] [--text-only] [--no-restart]"
      echo "  --dry-run      Show what would change without writing"
      echo "  --text-only    Only include models that accept text input"
      echo "  --no-restart   Skip gateway restart after sync"
      exit 0
      ;;
    *) echo "Unknown option: $arg" >&2; exit 1 ;;
  esac
done

for cmd in curl jq; do
  command -v "$cmd" >/dev/null 2>&1 || { echo "Error: $cmd is required but not installed." >&2; exit 1; }
done

[ -f "$OPENCLAW_CONFIG" ] || { echo "Error: $OPENCLAW_CONFIG not found." >&2; exit 1; }

echo "Fetching models from OpenRouter..."
raw=$(curl -sf "$API_URL") || { echo "Error: failed to fetch models from $API_URL" >&2; exit 1; }

text_filter='true'
if $TEXT_ONLY; then
  text_filter='(.architecture.input_modalities | index("text") != null)'
fi

free_models=$(echo "$raw" | jq --arg tf "$text_filter" '
  [
    .data[]
    | select(.pricing.prompt == "0" and .pricing.completion == "0")
    | select(
        if $tf == "true" then true
        else (.architecture.input_modalities | index("text") != null)
        end
      )
    | {
        id: .id,
        name: (
          if (.name | test("\\(free\\)$")) then .name
          else (.name + " (free)")
          end
        ),
        contextWindow: .context_length,
        input: [
          if (.architecture.input_modalities | index("text") != null) then "text" else empty end,
          if (.architecture.input_modalities | index("image") != null) then "image" else empty end
        ],
        reasoning: ((.supported_parameters // []) | index("include_reasoning") != null),
        cost: { cacheRead: 0, cacheWrite: 0, input: 0, output: 0 }
      }
  ]
')

new_count=$(echo "$free_models" | jq 'length')
echo "Found $new_count free models on OpenRouter."

existing_provider=$(jq -r '.models.providers.openrouter // empty' "$OPENCLAW_CONFIG")

if [ -z "$existing_provider" ]; then
  existing_models="[]"
  echo "No existing openrouter provider found — will create one."
else
  existing_models=$(jq '.models.providers.openrouter.models // []' "$OPENCLAW_CONFIG")
fi

existing_count=$(echo "$existing_models" | jq 'length')

merged=$(jq -n --argjson existing "$existing_models" --argjson incoming "$free_models" '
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
  echo "$merged" | jq '.[].id'
  echo ""
  echo "No changes written (--dry-run)."
  exit 0
fi

tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT

jq --argjson models "$merged" '
  .models.providers.openrouter //= {
    "api": "openai",
    "apiKey": "REPLACE_ME",
    "baseUrl": "https://openrouter.ai/api/v1"
  }
  | .models.providers.openrouter.models = $models
  | (.agents.defaults.models // {}) as $existing
  | ([$models[].id] | map({("openrouter/" + .): {}}) | add // {}) as $or_entries
  | .agents.defaults.models = ($existing + $or_entries)
' "$OPENCLAW_CONFIG" > "$tmp"

mv "$tmp" "$OPENCLAW_CONFIG"
echo "Updated $OPENCLAW_CONFIG with $merged_count openrouter models."

if ! $NO_RESTART && command -v openclaw >/dev/null 2>&1; then
  echo "Restarting openclaw gateway..."
  openclaw gateway restart && echo "Gateway restarted." || echo "Warning: gateway restart failed." >&2
fi
