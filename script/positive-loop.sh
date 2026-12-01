#!/usr/bin/env bash
# One positive two-origin loop: origin A on Base Sepolia followed immediately by
# origin B on Unichain Sepolia, both inside the gate's 3 s freshness window, then
# wait for the Lasna reaction and the authenticated rescue callback on Base.
#
#   LOOPS=1 bash script/positive-loop.sh
#
# Every leg is read back from the chain; nothing is assumed. Rows are appended to
# .latency/positive.jsonl. A loop that produces no callback is recorded as a
# failure row with its hashes, not dropped.
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
set -a
# shellcheck disable=SC1091
. ./.env.local
set +a

CAST="${CAST:-$HOME/.foundry/bin/cast}"
BASE_RPC="$BASE_SEPOLIA_RPC_URL"
UNI_RPC="$UNICHAIN_SEPOLIA_RPC_URL"
LASNA_RPC="$LASNA_RPC_URL"
SYSTEM=0x8888888888888888888888888888888888888888
KEY="${DEPLOYER_KEY:-}"
[ -n "$KEY" ] || { echo "no key"; exit 1; }
ASSET=$(cast keccak "ETH")

LOOPS="${LOOPS:-1}"
POS="${POSITION_ID:-1}"
WICK="${WICK:-0.5e18}"
COLL="${COLL:-18000000000000000}"
DEBT="${DEBT:-12000000000000000}"
OUT=".latency/positive.jsonl"
mkdir -p .latency

RESCUE_EV='RescueExecuted(uint256,uint256,uint256,uint256,uint256,uint256,uint256,uint256)'
say() { echo "[$(date -u +%H:%M:%SZ)] $*"; }
blk() { cast receipt "$1" --rpc-url "$2" blockNumber; }
ts() { cast block "$1" --rpc-url "$2" -f timestamp; }

for i in $(seq 1 "$LOOPS"); do
  say "=== loop $i (position $POS) ==="
  a0=$(cast block-number --rpc-url "$BASE_RPC")
  l0=$(cast block-number --rpc-url "$LASNA_RPC")

  # origin A: arm the beacon with the danger price
  txA=$(cast send "$PRICE_BEACON_ADDRESS" \
        "emitPrice(bytes32,uint256,uint256,uint256,uint256,bool)" \
        "$ASSET" "$POS" "$WICK" "$COLL" "$DEBT" true \
        --private-key "$KEY" --rpc-url "$BASE_RPC" --json | jq -r '.transactionHash // empty')
  if [ -z "$txA" ]; then say "origin A failed; abort"; break; fi
  say "origin A $txA"

  # origin B: immediately after, on the other chain
  txB=$(cast send "$POOL_BEACON_ADDRESS" \
        "emitPoolDanger(bytes32,uint256,uint256,bool,uint112,uint112)" \
        "$ASSET" "$POS" "$WICK" true 100 60 \
        --private-key "$KEY" --rpc-url "$UNI_RPC" --json | jq -r '.transactionHash // empty')
  if [ -z "$txB" ]; then say "origin B failed; recording"; break; fi
  say "origin B $txB"

  # reaction on Lasna: a system log naming the gate
  txR=""
  for _ in $(seq 1 24); do
    sleep 4
    lc=$(cast block-number --rpc-url "$LASNA_RPC")
    txR=$(cast logs --json --address "$SYSTEM" --from-block "$l0" --to-block "$lc" --rpc-url "$LASNA_RPC" \
        | jq -r --arg g "${REACTIVE_CONTRACT_ADDRESS#0x}" \
            '.[] | select(((.data // "") + (.topics|join(""))) | ascii_downcase | contains($g)) | .transactionHash' 2>/dev/null | head -1)
    [ -n "$txR" ] && break
  done
  say "reaction ${txR:-NONE}"

  # callback on Base
  txC=""
  for _ in $(seq 1 24); do
    sleep 4
    txC=$(cast logs --json --address "$RESCUE_GATE_ADDRESS" --from-block "$a0" --rpc-url "$BASE_RPC" "$RESCUE_EV" 2>/dev/null \
          | jq -r 'if type=="array" and length>0 then .[0].transactionHash else empty end' 2>/dev/null)
    [ -n "$txC" ] && break
  done
  say "callback ${txC:-NONE}"

  rec() { printf '%s\n' "$1" >> "$OUT"; }
  if [ -z "$txC" ]; then
    rec "{\"loop\":$i,\"status\":\"no_callback\",\"pos\":$POS,\"txA\":\"$txA\",\"txB\":\"$txB\",\"txR\":\"${txR}\",\"txC\":\"\"}"
    say "no callback; recorded"
    sleep 62
    continue
  fi

  bA=$(blk "$txA" "$BASE_RPC"); bB=$(blk "$txB" "$UNI_RPC")
  bR=$(blk "$txR" "$LASNA_RPC"); bC=$(blk "$txC" "$BASE_RPC")
  tsA=$(ts "$bA" "$BASE_RPC"); tsB=$(ts "$bB" "$UNI_RPC")
  tsR=$(ts "$bR" "$LASNA_RPC"); tsC=$(ts "$bC" "$BASE_RPC")
  execLog=$(cast receipt "$txC" --rpc-url "$BASE_RPC" --json \
            | jq -c '[.logs[] | select(.topics[0]=="0x755e74ff33284dda42708827aa284a5b533886b30bf13013a1ffeb959f188108")][0] // null')

  rec "{\"loop\":$i,\"status\":\"ok\",\"pos\":$POS,\"txA\":\"$txA\",\"txB\":\"$txB\",\"txR\":\"$txR\",\"txC\":\"$txC\",\"bA\":$bA,\"bB\":$bB,\"bR\":$bR,\"bC\":$bC,\"tsA\":$tsA,\"tsB\":$tsB,\"tsR\":$tsR,\"tsC\":$tsC,\"latency\":$(( tsC - (tsA > tsB ? tsA : tsB) )),\"execLog\":$execLog}"
  say "A ts=$tsA B ts=$tsB reaction ts=$tsR callback ts=$tsC latency=$(( tsC - (tsA > tsB ? tsA : tsB) ))s"

  sleep 62
done
