#!/usr/bin/env bash
# Repeat the two-origin agreement loop on the deployed testnet contracts and
# record every leg from the chain afterwards. Nothing here is estimated: each
# row is assembled from receipts and block headers read back after the fact.
#
#   LOOPS=10 bash script/latency-loop.sh
#
# One loop = origin A danger report (Base Sepolia) + origin B danger report
# (Unichain Sepolia) inside the gate's freshness window, the gate's reaction on
# Lasna, and the authenticated rescue callback back on Base Sepolia.
#
# Distinct statuses are recorded. "no_callback" is a real result, not an error:
# it means the pair did not complete the loop and is recorded with the reason.
# Written for bash 3.2 (no associative arrays). Output: .latency/rounds.jsonl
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
KEY="${DEPLOYER_KEY:-${REACTIVE_KEY:-}}"
[ -n "$KEY" ] || { echo "no key in .env.local"; exit 1; }
ASSET=$(cast keccak "ETH")

LOOPS="${LOOPS:-1}"
POS="${POSITION_ID:-1}"
WICK="${WICK:-0.5e18}"
COLL=40000000000000000   # 0.04 collateral, matches the recorded run
DEBT=20000000000000000   # 0.02 debt
FUND=10000000000000000   # 0.01 rescue allowance per position
MIN_LASNA="${MIN_LASNA:-0.03}"
MIN_BASE="${MIN_BASE:-0.004}"
MIN_UNI="${MIN_UNI:-0.0003}"
RESCUE_EV='RescueExecuted(uint256,uint256,uint256,uint256,uint256,uint256,uint256,uint256)'
OUT=".latency/rounds.jsonl"
mkdir -p .latency

SIGNER=$(cast wallet address --private-key "$KEY")
low() { awk -v a="$1" -v b="$2" 'BEGIN{exit !(a<b)}'; }
say() { echo "[$(date -u +%H:%M:%SZ)] $*"; }
eth() { awk -v w="$1" 'BEGIN{printf "%.18f\n", w/1e18}'; }

# Open a new position when the current one no longer needs a rescue, so every
# loop has real work for the gate to do.
ensure_position() {
  local needed next
  needed=$(cast call "$POSITION_VAULT_ADDRESS" "neededToReachTargetHF(uint256)(uint256)" "$POS" --rpc-url "$BASE_RPC" 2>/dev/null | awk '{print $1}')
  if [ -n "$needed" ] && [ "$needed" != "0" ]; then say "position $POS needs a rescue (needed=$needed)"; return 0; fi
  next=$(cast call "$POSITION_VAULT_ADDRESS" "nextPositionId()(uint256)" --rpc-url "$BASE_RPC" | awk '{print $1}')
  POS="$next"
  say "opening position $POS (collateral 0.04, debt 0.02, allowance 0.01)"
  cast send "$POSITION_VAULT_ADDRESS" "openPosition(bytes32,uint256)" "$ASSET" "$DEBT" \
    --value "$COLL" --private-key "$KEY" --rpc-url "$BASE_RPC" --json | jq -r .transactionHash
  cast send "$POSITION_VAULT_ADDRESS" "fundRescue(uint256)" "$POS" \
    --value "$FUND" --private-key "$KEY" --rpc-url "$BASE_RPC" --json | jq -r .transactionHash
}

# Keep the gate solvent. _coverDebt() fires inside react() and can only pay
# from the gate's own balance, so top the gate up to debt + headroom.
pay_debt() {
  local debt gateBal topup
  debt=$(cast call "$SYSTEM" "debt(address)(uint256)" "$REACTIVE_CONTRACT_ADDRESS" --rpc-url "$LASNA_RPC" | awk '{print $1}')
  gateBal=$(cast balance "$REACTIVE_CONTRACT_ADDRESS" --rpc-url "$LASNA_RPC")
  say "gate debt=$debt wei ; gate balance=$gateBal wei"
  if [ "$debt" != "0" ]; then
    topup=$(( debt * 3 ))
    say "funding gate with $(eth "$topup") lREACT for debt + headroom"
    cast send "$REACTIVE_CONTRACT_ADDRESS" --value "$topup" \
      --private-key "$KEY" --rpc-url "$LASNA_RPC" --json | jq -r .transactionHash
  fi
}

for i in $(seq 1 "$LOOPS"); do
  say "=== loop $i ==="
  ensure_position

  BAL_BASE=$(cast balance "$SIGNER" --rpc-url "$BASE_RPC" --ether)
  BAL_UNI=$(cast balance "$SIGNER" --rpc-url "$UNI_RPC" --ether)
  BAL_LAS=$(cast balance "$SIGNER" --rpc-url "$LASNA_RPC" --ether)
  say "balances base=$BAL_BASE uni=$BAL_UNI lasna=$BAL_LAS"

  if low "$BAL_LAS" "$MIN_LASNA"; then say "STOP: lasna signer below $MIN_LASNA lREACT"; break; fi
  if low "$BAL_BASE" "$MIN_BASE";   then say "STOP: base below $MIN_BASE ETH"; break; fi
  if low "$BAL_UNI" "$MIN_UNI";     then say "STOP: unichain below $MIN_UNI ETH"; break; fi

  pay_debt

  a0=$(cast block-number --rpc-url "$BASE_RPC")
  u0=$(cast block-number --rpc-url "$UNI_RPC")
  l0=$(cast block-number --rpc-url "$LASNA_RPC")

  txA=$(cast send "$PRICE_BEACON_ADDRESS" \
        "emitPrice(bytes32,uint256,uint256,uint256,uint256,bool)" \
        "$ASSET" "$POS" "$WICK" "$COLL" "$DEBT" true \
        --private-key "$KEY" --rpc-url "$BASE_RPC" --json | jq -r .transactionHash)
  say "origin A $txA"

  txB=$(cast send "$POOL_BEACON_ADDRESS" \
        "emitPoolDanger(bytes32,uint256,uint256,bool,uint112,uint112)" \
        "$ASSET" "$POS" "$WICK" true 100 60 \
        --private-key "$KEY" --rpc-url "$UNI_RPC" --json | jq -r .transactionHash)
  say "origin B $txB"

  # the gate's reaction on Lasna: a system log naming the gate as the callee
  txR=""
  for _ in $(seq 1 30); do
    sleep 4
    lc=$(cast block-number --rpc-url "$LASNA_RPC")
    txR=$(cast logs --json --address "$SYSTEM" --from-block "$l0" --to-block "$lc" --rpc-url "$LASNA_RPC" \
        | jq -r --arg g "${REACTIVE_CONTRACT_ADDRESS#0x}" \
            '.[] | select(((.data // "") | tostring | ascii_downcase | contains($g))) | .transactionHash' | head -1)
    [ -n "$txR" ] && break
  done
  say "reaction ${txR:-NONE}"

  # the authenticated callback on Base Sepolia
  txC=""
  for _ in $(seq 1 30); do
    sleep 4
    n=$(cast logs --json --address "$RESCUE_GATE_ADDRESS" --from-block "$a0" --rpc-url "$BASE_RPC" "$RESCUE_EV" 2>/dev/null | jq 'length')
    if [ "${n:-0}" -gt 0 ]; then
      txC=$(cast logs --json --address "$RESCUE_GATE_ADDRESS" --from-block "$a0" --rpc-url "$BASE_RPC" "$RESCUE_EV" | jq -r '.[0].transactionHash')
      break
    fi
  done
  say "callback ${txC:-NONE}"

  bA=$(cast receipt "$txA" --rpc-url "$BASE_RPC" blockNumber)
  bB=$(cast receipt "$txB" --rpc-url "$UNI_RPC" blockNumber)
  tsA=$(cast block "$bA" --rpc-url "$BASE_RPC" -f timestamp)
  tsB=$(cast block "$bB" --rpc-url "$UNI_RPC" -f timestamp)

  if [ -z "$txC" ]; then
    status="no_callback"
    echo "{\"loop\":$i,\"status\":\"$status\",\"pos\":$POS,\"txA\":\"$txA\",\"txB\":\"$txB\",\"txR\":\"$txR\",\"txC\":\"\",\"blockA\":\"$bA\",\"blockB\":\"$bB\",\"tsA\":$tsA,\"tsB\":$tsB,\"balBasePre\":\"$BAL_BASE\",\"balUniPre\":\"$BAL_UNI\",\"balLasPre\":\"$BAL_LAS\"}" >> "$OUT"
    say "no callback within 120s; recorded as $status"
    sleep 62
    continue
  fi

  bR=$(cast receipt "$txR" --rpc-url "$LASNA_RPC" blockNumber)
  bC=$(cast receipt "$txC" --rpc-url "$BASE_RPC" blockNumber)
  tsR=$(cast block "$bR" --rpc-url "$LASNA_RPC" -f timestamp)
  tsC=$(cast block "$bC" --rpc-url "$BASE_RPC" -f timestamp)
  logC=$(cast receipt "$txC" --rpc-url "$BASE_RPC" --json | jq -c "[.logs[] | select(.topics[0]==\"0x755e74ff33284dda42708827aa284a5b533886b30bf13013a1ffeb959f188108\")][0]")
  lasAfter=$(cast balance "$SIGNER" --rpc-url "$LASNA_RPC" --ether)
  debtAfter=$(cast call "$SYSTEM" "debt(address)(uint256)" "$REACTIVE_CONTRACT_ADDRESS" --rpc-url "$LASNA_RPC" | awk '{print $1}')

  echo "{\"loop\":$i,\"status\":\"ok\",\"pos\":$POS,\"txA\":\"$txA\",\"txB\":\"$txB\",\"txR\":\"$txR\",\"txC\":\"$txC\",\"blockA\":\"$bA\",\"blockB\":\"$bB\",\"blockR\":\"$bR\",\"blockC\":\"$bC\",\"tsA\":$tsA,\"tsB\":$tsB,\"tsR\":$tsR,\"tsC\":$tsC,\"lasAfter\":\"$lasAfter\",\"debtAfter\":\"$debtAfter\",\"balBasePre\":\"$BAL_BASE\",\"balUniPre\":\"$BAL_UNI\",\"balLasPre\":\"$BAL_LAS\",\"execLog\":$logC}" >> "$OUT"
  lat=$(( tsC - (tsA > tsB ? tsA : tsB) ))
  say "A ts=$tsA  B ts=$tsB  reaction ts=$tsR  callback ts=$tsC  -> latency ${lat}s"

  sleep 62
done
