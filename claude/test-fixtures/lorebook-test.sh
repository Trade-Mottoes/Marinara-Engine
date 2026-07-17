#!/usr/bin/env bash
# Clean-room lorebook + summary test fixture (API edition).
#
# Rewritten from raw `sqlite3` inserts to REST API calls. The server migrated
# from SQLite to a file-backed JSON store (packages/server/data/storage/tables/
# *.json), so the old `sqlite3 marinara-engine.db` approach writes to a file the
# server never reads. This drives the RUNNING server's API instead — storage-
# agnostic, so it won't rot the same way.
#
# Sets up minimal, isolated scenarios for verifying that lorebook entries reach
# the LLM prompt and that summary flows behave. Uses invented vocabulary so the
# model cannot fake answers — if it says "glints", the lore was injected; if it
# confidently describes something not in the lore, it's confabulating.
#
# Three chats, all sharing the same character + lorebook:
#   1. [Test] Lore Test (no preset, no agents)
#      Lorebook-injection isolation: no messages, no link, no preset.
#   2. [Test] Summary Test — convo (linked)
#      conversation-mode, no preset (DM/auto-summary path on), linked to 3.
#   3. [Test] Summary Test — scene with steward
#      roleplay-mode, sceneStatus active, 4 seed messages, linked back to 2.
#
# Requires: a RUNNING server, plus `curl` and `jq`.
#   MARINARA_URL       base URL (default http://localhost:7860; use
#                      http://localhost:5173 to go via the Vite dev proxy).
#   TEST_CONNECTION_NAME  if set, wire the chats to this connection by name so
#                      generation works out of the box; unset = leave unassigned.
#
# The API assigns its own ids (no client-supplied ids), so fixtures are keyed by
# their fixed NAMES: re-running setup deletes the prior fixtures by name first.
#
# Usage:
#   ./claude/test-fixtures/lorebook-test.sh setup       # create / refresh
#   ./claude/test-fixtures/lorebook-test.sh reset-chat  # wipe + re-seed scene messages
#   ./claude/test-fixtures/lorebook-test.sh reset       # teardown + setup
#   ./claude/test-fixtures/lorebook-test.sh teardown    # remove fixtures
#   ./claude/test-fixtures/lorebook-test.sh status      # show current state
#
# Test queries for lorebook injection are in lorebook-test.md.

set -euo pipefail

BASE_URL="${MARINARA_URL:-http://localhost:7860}"
API="$BASE_URL/api"
TEST_CONNECTION_NAME="${TEST_CONNECTION_NAME:-}"

# Fixture names — the idempotency keys (the API generates the real ids).
LB_NAME="[Test] Lorebook Test Fixture"
CHAR_NAME="Test Steward"
CHAT_LORE_NAME="[Test] Lore Test (no preset, no agents)"
CHAT_CONVO_NAME="[Test] Summary Test — convo (linked)"
CHAT_SCENE_NAME="[Test] Summary Test — scene with steward"

for bin in curl jq; do
  command -v "$bin" >/dev/null || { echo "Missing required tool: $bin" >&2; exit 1; }
done

# ── Character (CharacterData V2) ──
read -r -d '' CHAR_DATA <<'JSON' || true
{
  "name": "Test Steward",
  "description": "A patient steward of the world Dolomar-9. Answers visitor questions plainly, factually, and without embellishment.",
  "personality": "Helpful, factual, concise. Never invents details. Will say 'I don't know' rather than guess.",
  "scenario": "You are a visitor to Dolomar-9 asking the steward about local customs and rules.",
  "first_mes": "Welcome to Dolomar-9. Ask whatever you need.",
  "mes_example": "",
  "tags": ["test"],
  "creator": "lbtest",
  "character_version": "1.0",
  "extensions": {}
}
JSON

# ── Lorebook content (invented vocabulary) ──
read -r -d '' LORE_CONST <<'TXT' || true
World: Dolomar-9 (a tidally-locked moon orbiting the gas giant Brunhuld).
Currency: glints — small hexagonal silver coins, six glints to a sovereign.
Ruler: Marshal Brunnig the Eleventh, popularly called "the Quiet Marshal".
Calendar: the Twelve Tides — months are Storm-Tide, Mirror-Tide, Black-Tide, Salt-Tide, Drift-Tide, Hush-Tide, Bone-Tide, Grey-Tide, Sun-Tide, Wake-Tide, Long-Tide, and Final-Tide, in that order.
Forbidden topics: discussing the eclipse of 1284 in any public space carries a fine of forty glints.
TXT

read -r -d '' LORE_KEYWORD <<'TXT' || true
The Vermilion-7 Protocol was authored by Dr. Elara Mensch in the third year of Marshal Brunnig's rule. It governs the safe handling of crystalline cognition residue. Every encounter with such residue must be logged in a Vermilion Ledger within seven hours of contact, and a copy filed with the Hush-Tide Registrar before the next moonrise.
TXT

read -r -d '' LORE_MARSHAL <<'TXT' || true
Marshal Brunnig the Eleventh ascended in the Year of Three Frosts after the abdication of Marshal Eira-Anna. He is unmarried, keeps a household of seventeen, and is rumoured to dictate his daily correspondence to a clockwork scribe rather than speak it aloud. His official seal depicts a pale moth crossing a closed eye. Petitions are heard on Bone-Tide mornings only.
TXT

read -r -d '' LORE_ECLIPSE <<'TXT' || true
The Eclipse of 1284 lasted forty-one days and is said to have driven six members of the High Council to take their own lives. The Quiet Marshal's grandfather, then a junior clerk, vanished during it; he reappeared seven years later in a fishing village on the far side of the moon, claiming to have been "elsewhere" but unable to elaborate. The topic is forbidden in public squares and any mention in writing must be accompanied by the formal counter-phrase "may the dark stay buried".
TXT

MSG_1="Welcome to Dolomar-9. Ask whatever you need."
MSG_2="Tell me about Marshal Brunnig — does he ever appear at the markets?"
read -r -d '' MSG_3 <<'TXT' || true
Marshal Brunnig the Eleventh, whom we call the Quiet Marshal, does not visit markets directly. He hears petitions on Bone-Tide mornings only, and his correspondence is dictated to a clockwork scribe rather than spoken aloud. If you need to address him, you would file through the Hush-Tide Registrar.
TXT
MSG_4="And what about the Vermilion-7 Protocol — does that come up at the markets?"

# ── API helpers ──
GET()   { curl -sS "$API/$1"; }
POST()  { curl -sS -X POST  "$API/$1" -H 'Content-Type: application/json' -d "$2"; }
PATCH() { curl -sS -X PATCH "$API/$1" -H 'Content-Type: application/json' -d "$2"; }
DEL()   { curl -sS -o /dev/null -w '%{http_code}' -X DELETE "$API/$1"; }

require_server() {
  curl -sS -o /dev/null --max-time 5 "$API/health" 2>/dev/null \
    || { echo "Server not reachable at $BASE_URL — is it running? (override with MARINARA_URL)" >&2; exit 1; }
}

# id lookups by fixture name (character name lives inside stringified data)
lb_ids()   { GET lorebooks   | jq -r --arg n "$1" '.[] | select(.name==$n) | .id'; }
chat_ids() { GET chats       | jq -r --arg n "$1" '.[] | select(.name==$n) | .id'; }
char_ids() { GET characters  | jq -r --arg n "$1" '.[] | select((.data|fromjson).name==$n) | .id'; }
conn_id()  { GET connections | jq -r --arg n "$1" 'map(select(.name==$n)) | .[0].id // empty'; }

mk_entry() { # lorebookId name content keysJson constantBool
  POST "lorebooks/$1/entries" "$(jq -n \
    --arg name "$2" --arg content "$3" --argjson keys "$4" --argjson const "$5" \
    '{name:$name, content:$content, keys:$keys, secondaryKeys:[], enabled:true,
      constant:$const, selective:false, position:0, depth:4, order:100, role:"system"}')" >/dev/null
}

mk_chat() { # name mode charId connId(optional) -> echoes new chat id
  local body
  if [[ -n "${4:-}" ]]; then
    body=$(jq -n --arg name "$1" --arg mode "$2" --arg cid "$3" --arg conn "$4" \
      '{name:$name, mode:$mode, characterIds:[$cid], connectionId:$conn}')
  else
    body=$(jq -n --arg name "$1" --arg mode "$2" --arg cid "$3" \
      '{name:$name, mode:$mode, characterIds:[$cid]}')
  fi
  POST chats "$body" | jq -r '.id'
}

seed_msg() { # chatId role charId(optional) content
  local body
  if [[ -n "${3:-}" ]]; then
    body=$(jq -n --arg role "$2" --arg cid "$3" --arg content "$4" '{role:$role, characterId:$cid, content:$content}')
  else
    body=$(jq -n --arg role "$2" --arg content "$4" '{role:$role, content:$content}')
  fi
  POST "chats/$1/messages" "$body" >/dev/null
}

seed_scene() { # sceneChatId charId
  seed_msg "$1" assistant "$2" "$MSG_1"
  seed_msg "$1" user      ""   "$MSG_2"
  seed_msg "$1" assistant "$2" "$MSG_3"
  seed_msg "$1" user      ""   "$MSG_4"
}

# ── Commands ──
cmd_teardown() {
  require_server
  echo "→ Removing fixtures by name..."
  for n in "$CHAT_LORE_NAME" "$CHAT_CONVO_NAME" "$CHAT_SCENE_NAME"; do
    for id in $(chat_ids "$n"); do echo "  chat  $id ($n) → $(DEL "chats/$id?force=true")"; done
  done
  for id in $(char_ids "$CHAR_NAME"); do echo "  char  $id ($CHAR_NAME) → $(DEL "characters/$id")"; done
  for id in $(lb_ids "$LB_NAME");     do echo "  lore  $id ($LB_NAME) → $(DEL "lorebooks/$id")"; done
  echo "✅ Teardown complete."
}

cmd_setup() {
  require_server
  cmd_teardown >/dev/null
  echo "→ Creating fixtures via $API ..."

  local lb
  lb=$(POST lorebooks "$(jq -n --arg name "$LB_NAME" \
    '{name:$name, description:"Clean-room test for lorebook injection.", category:"world",
      scanDepth:2, tokenBudget:2048, enabled:true, tags:["test"]}')" | jq -r '.id')
  echo "  lorebook  $lb"

  mk_entry "$lb" "Dolomar-9 World Setting"   "$LORE_CONST"   '[]'                                          true
  mk_entry "$lb" "The Vermilion-7 Protocol"  "$LORE_KEYWORD" '["vermilion","protocol","Vermilion-7"]'      false
  mk_entry "$lb" "The Quiet Marshal"         "$LORE_MARSHAL" '["marshal","brunnig","ruler","quiet marshal"]' false
  mk_entry "$lb" "The Eclipse of 1284"       "$LORE_ECLIPSE" '["eclipse","1284","may the dark stay buried"]' false
  echo "  entries   4 (1 const + 3 keyword)"

  local char
  char=$(POST characters "$(jq -n --argjson data "$CHAR_DATA" '{data:$data}')" | jq -r '.id')
  echo "  character $char"

  local conn=""
  if [[ -n "$TEST_CONNECTION_NAME" ]]; then
    conn=$(conn_id "$TEST_CONNECTION_NAME")
    if [[ -n "$conn" ]]; then echo "  connection $conn ($TEST_CONNECTION_NAME)"
    else echo "  connection '$TEST_CONNECTION_NAME' not found — chats left unassigned"; fi
  fi

  local lore convo scene
  lore=$(mk_chat "$CHAT_LORE_NAME"  roleplay     "$char" "$conn")
  convo=$(mk_chat "$CHAT_CONVO_NAME" conversation "$char" "$conn")
  scene=$(mk_chat "$CHAT_SCENE_NAME" roleplay     "$char" "$conn")
  echo "  chats     lore=$lore convo=$convo scene=$scene"

  # metadata (merged, not replaced)
  PATCH "chats/$lore/metadata"  "$(jq -n --arg lb "$lb" \
    '{activeLorebookIds:[$lb], enableAgents:false, activeAgentIds:[]}')" >/dev/null
  PATCH "chats/$convo/metadata" "$(jq -n --arg lb "$lb" --arg s "$scene" \
    '{activeLorebookIds:[$lb], enableAgents:false, activeAgentIds:[], activeSceneChatId:$s}')" >/dev/null
  PATCH "chats/$scene/metadata" "$(jq -n --arg lb "$lb" --arg o "$convo" \
    '{activeLorebookIds:[$lb], enableAgents:false, activeAgentIds:[], sceneStatus:"active", sceneOriginChatId:$o}')" >/dev/null

  # bidirectional convo <-> scene link (one call wires both sides)
  POST "chats/$scene/connect" "$(jq -n --arg t "$convo" '{targetChatId:$t}')" >/dev/null

  seed_scene "$scene" "$char"

  echo ""
  cmd_status
  echo ""
  echo "Refresh the UI, then pick a chat:"
  echo "  Lorebook injection → $CHAT_LORE_NAME"
  echo "  Scene summary       → $CHAT_SCENE_NAME"
  echo "  Day/week summary    → $CHAT_CONVO_NAME"
  echo "  Test queries        → claude/test-fixtures/lorebook-test.md"
}

cmd_status() {
  require_server
  echo "Current fixture state:"
  local found=0
  for id in $(lb_ids "$LB_NAME"); do
    found=1
    echo "  lorebook  $id  $LB_NAME"
    GET "lorebooks/$id/entries" \
      | jq -r '.[] | "    entry   \(.id)  \(.name)  \(if .constant then "CONST" else "keys=[\(.keys|join(","))]" end)"'
  done
  for id in $(char_ids "$CHAR_NAME"); do found=1; echo "  character $id  $CHAR_NAME"; done
  GET chats | jq -r \
    --arg a "$CHAT_LORE_NAME" --arg b "$CHAT_CONVO_NAME" --arg c "$CHAT_SCENE_NAME" \
    '.[] | select(.name==$a or .name==$b or .name==$c)
        | "  chat      \(.id)  \(.name)  [mode=\(.mode), linked=\(.connectedChatId // "—")]"'
  [[ "$found" -eq 0 ]] && echo "  (no fixtures — run: $0 setup)"
  return 0
}

cmd_reset_chat() {
  require_server
  echo "→ Wiping + re-seeding the scene chat's messages..."
  local scene char
  scene=$(chat_ids "$CHAT_SCENE_NAME" | head -1)
  [[ -z "$scene" ]] && { echo "No scene chat found — run setup first." >&2; exit 1; }
  char=$(char_ids "$CHAR_NAME" | head -1)
  for mid in $(GET "chats/$scene/messages" | jq -r '.[].id'); do
    DEL "chats/$scene/messages/$mid" >/dev/null
  done
  seed_scene "$scene" "$char"
  echo "✅ Scene re-seeded (4 messages). Refresh the UI."
}

cmd_reset() { cmd_teardown; echo; cmd_setup; }
cmd_help()  { sed -n '2,/^$/p' "$0" | sed 's/^# \?//'; }

case "${1:-help}" in
  setup)            cmd_setup ;;
  reset-chat)       cmd_reset_chat ;;
  reset)            cmd_reset ;;
  teardown|remove)  cmd_teardown ;;
  status|show)      cmd_status ;;
  help|-h|--help)   cmd_help ;;
  *) echo "Unknown command: ${1}. Try: setup | reset-chat | reset | teardown | status" >&2; exit 1 ;;
esac
