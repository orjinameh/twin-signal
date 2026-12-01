/**
 * Chain + contract configuration for twin-signal.
 * No secrets here; addresses are public. RPC URLs come from env with public testnet defaults.
 * Server-side env names vs NEXT_PUBLIC_* mirrors for client components.
 */

export const LASNA_CHAIN_ID = 5318007;
export const BASE_SEPOLIA_CHAIN_ID = 84532;
export const UNICHAIN_SEPOLIA_CHAIN_ID = 1301;

export const LASNA_RPC_URL =
  process.env.LASNA_RPC_URL ?? process.env.NEXT_PUBLIC_LASNA_RPC_URL ?? "https://lasna-rpc.rnk.dev/";
export const BASE_SEPOLIA_RPC_URL =
  process.env.BASE_SEPOLIA_RPC_URL ?? process.env.NEXT_PUBLIC_BASE_SEPOLIA_RPC_URL ?? "https://sepolia.base.org";
export const UNICHAIN_SEPOLIA_RPC_URL =
  process.env.UNICHAIN_SEPOLIA_RPC_URL ??
  process.env.NEXT_PUBLIC_UNICHAIN_SEPOLIA_RPC_URL ??
  "https://sepolia.unichain.org";

/** Reactive system contract (shared mainnet + Lasna). */
export const SYSTEM_CONTRACT_ADDRESS = "0x8888888888888888888888888888888888888888" as const;
/** Base Sepolia callback proxy (authenticated delivery). */
export const BASE_SEPOLIA_CALLBACK_PROXY = "0x476F44b11F5C942c58f4c8E3d0300E5710743585" as const;
/** Unichain Sepolia callback proxy (documented; origin-only in this product). */
export const UNICHAIN_SEPOLIA_CALLBACK_PROXY = "0x775c9B990ADe401060B78D0e98684eEf8d2466C1" as const;

export type Address = `0x${string}`;

function envAddr(name: string, publicName?: string): Address | null {
  const v =
    process.env[name] ??
    (publicName ? process.env[publicName] : undefined) ??
    null;
  if (!v) return null;
  return v as Address;
}

export const addresses = {
  reactive: () => envAddr("REACTIVE_CONTRACT_ADDRESS", "NEXT_PUBLIC_REACTIVE_CONTRACT_ADDRESS"),
  priceBeacon: () => envAddr("PRICE_BEACON_ADDRESS", "NEXT_PUBLIC_PRICE_BEACON_ADDRESS"),
  poolBeacon: () => envAddr("POOL_BEACON_ADDRESS", "NEXT_PUBLIC_POOL_BEACON_ADDRESS"),
  rescueGate: () => envAddr("RESCUE_GATE_ADDRESS", "NEXT_PUBLIC_RESCUE_GATE_ADDRESS"),
  positionVault: () => envAddr("POSITION_VAULT_ADDRESS", "NEXT_PUBLIC_POSITION_VAULT_ADDRESS"),
  callbackProxy: () => (BASE_SEPOLIA_CALLBACK_PROXY as Address),
};

export interface ChainInfo {
  id: number;
  name: string;
  rpcUrl: string;
  explorerTxBase: string;
  explorerAddressBase: string;
  nativeSymbol: string;
}

export const chains: Record<"lasna" | "base" | "unichain", ChainInfo> = {
  lasna: {
    id: LASNA_CHAIN_ID,
    name: "Reactive Lasna",
    rpcUrl: LASNA_RPC_URL,
    explorerTxBase: "https://lasna.reactscan.net/tx/",
    explorerAddressBase: "https://lasna.reactscan.net/address/",
    nativeSymbol: "lREACT",
  },
  base: {
    id: BASE_SEPOLIA_CHAIN_ID,
    name: "Base Sepolia",
    rpcUrl: BASE_SEPOLIA_RPC_URL,
    explorerTxBase: "https://sepolia.basescan.org/tx/",
    explorerAddressBase: "https://sepolia.basescan.org/address/",
    nativeSymbol: "ETH",
  },
  unichain: {
    id: UNICHAIN_SEPOLIA_CHAIN_ID,
    name: "Unichain Sepolia",
    rpcUrl: UNICHAIN_SEPOLIA_RPC_URL,
    explorerTxBase: "https://sepolia.uniscan.xyz/tx/",
    explorerAddressBase: "https://sepolia.uniscan.xyz/address/",
    nativeSymbol: "ETH",
  },
};

export function explorerTx(chainKey: keyof typeof chains, txHash: string): string {
  return `${chains[chainKey].explorerTxBase}${txHash}`;
}
export function explorerAddress(chainKey: keyof typeof chains, address: string): string {
  return `${chains[chainKey].explorerAddressBase}${address}`;
}

/** Reactscan link for Lasna transactions. */
export function reactscanTx(txHash: string): string {
  return `https://lasna.reactscan.net/tx/${txHash}`;
}

// ---------- minimal ABIs (read-only) ----------

export const PriceBeaconAbi = [
  { type: "function", name: "lastPrice", stateMutability: "view", inputs: [{ name: "asset", type: "bytes32" }], outputs: [{ type: "uint256" }] },
  { type: "function", name: "owner", stateMutability: "view", inputs: [], outputs: [{ type: "address" }] },
  { type: "event", name: "PriceUpdated", inputs: [
    { name: "asset", type: "bytes32", indexed: true },
    { name: "positionId", type: "uint256", indexed: true },
    { name: "price", type: "uint256", indexed: false },
    { name: "collateral", type: "uint256", indexed: false },
    { name: "debt", type: "uint256", indexed: false },
    { name: "timestamp", type: "uint256", indexed: false },
    { name: "danger", type: "bool", indexed: false },
  ] },
] as const;

export const PoolBeaconAbi = [
  { type: "event", name: "PoolDanger", inputs: [
    { name: "asset", type: "bytes32", indexed: true },
    { name: "positionId", type: "uint256", indexed: true },
    { name: "spotPrice", type: "uint256", indexed: false },
    { name: "timestamp", type: "uint256", indexed: false },
    { name: "danger", type: "bool", indexed: false },
  ] },
] as const;

export const PositionVaultAbi = [
  { type: "function", name: "healthFactor", stateMutability: "view", inputs: [{ name: "positionId", type: "uint256" }], outputs: [{ type: "uint256" }] },
  { type: "function", name: "debtOf", stateMutability: "view", inputs: [{ name: "positionId", type: "uint256" }], outputs: [{ type: "uint256" }] },
  { type: "function", name: "collateralOf", stateMutability: "view", inputs: [{ name: "positionId", type: "uint256" }], outputs: [{ type: "uint256" }] },
  { type: "function", name: "rescueAllowanceOf", stateMutability: "view", inputs: [{ name: "positionId", type: "uint256" }], outputs: [{ type: "uint256" }] },
  { type: "function", name: "liquidatable", stateMutability: "view", inputs: [{ name: "positionId", type: "uint256" }], outputs: [{ type: "bool" }] },
  { type: "function", name: "neededToReachTargetHF", stateMutability: "view", inputs: [{ name: "positionId", type: "uint256" }], outputs: [{ type: "uint256" }] },
  { type: "function", name: "targetHealthFactor", stateMutability: "view", inputs: [], outputs: [{ type: "uint256" }] },
  { type: "function", name: "nextPositionId", stateMutability: "view", inputs: [], outputs: [{ type: "uint256" }] },
] as const;

export const RescueGateAbi = [
  { type: "function", name: "repayCap", stateMutability: "view", inputs: [], outputs: [{ type: "uint256" }] },
  { type: "function", name: "dailyCap", stateMutability: "view", inputs: [], outputs: [{ type: "uint256" }] },
  { type: "function", name: "cooldown", stateMutability: "view", inputs: [], outputs: [{ type: "uint256" }] },
  { type: "function", name: "freshnessWindow", stateMutability: "view", inputs: [], outputs: [{ type: "uint256" }] },
  { type: "function", name: "callbackProxy", stateMutability: "view", inputs: [], outputs: [{ type: "address" }] },
  { type: "function", name: "lastRescueAt", stateMutability: "view", inputs: [{ name: "positionId", type: "uint256" }], outputs: [{ type: "uint256" }] },
  { type: "function", name: "reactiveContract", stateMutability: "view", inputs: [], outputs: [{ type: "address" }] },
  { type: "event", name: "RescueExecuted", inputs: [
    { name: "positionId", type: "uint256", indexed: true },
    { name: "amount", type: "uint256", indexed: false },
    { name: "healthFactorBefore", type: "uint256", indexed: false },
    { name: "healthFactorAfter", type: "uint256", indexed: false },
    { name: "tsA", type: "uint256", indexed: false },
    { name: "tsB", type: "uint256", indexed: false },
    { name: "executedAt", type: "uint256", indexed: false },
    { name: "reactive", type: "uint256", indexed: false },
  ] },
] as const;

export const DualOriginGateAbi = [
  { type: "function", name: "freshnessWindow", stateMutability: "view", inputs: [], outputs: [{ type: "uint256" }] },
  { type: "function", name: "repayCap", stateMutability: "view", inputs: [], outputs: [{ type: "uint256" }] },
  { type: "function", name: "originA", stateMutability: "view", inputs: [], outputs: [{ type: "address" }] },
  { type: "function", name: "originB", stateMutability: "view", inputs: [], outputs: [{ type: "address" }] },
  { type: "function", name: "originAChain", stateMutability: "view", inputs: [], outputs: [{ type: "uint256" }] },
  { type: "function", name: "originBChain", stateMutability: "view", inputs: [], outputs: [{ type: "uint256" }] },
  { type: "function", name: "slots", stateMutability: "view", inputs: [{ name: "key", type: "bytes32" }], outputs: [
    { name: "ts", type: "uint256" }, { name: "price", type: "uint256" }, { name: "collateral", type: "uint256" },
    { name: "debt", type: "uint256" }, { name: "chainId", type: "uint256" }, { name: "emitter", type: "address" }, { name: "filled", type: "bool" },
  ] },
  { type: "event", name: "OriginRecorded", inputs: [
    { name: "key", type: "bytes32", indexed: true }, { name: "asset", type: "bytes32", indexed: true },
    { name: "positionId", type: "uint256", indexed: true }, { name: "chainId", type: "uint256", indexed: false },
    { name: "emitter", type: "address", indexed: false }, { name: "ts", type: "uint256", indexed: false }, { name: "count", type: "uint8", indexed: false },
  ] },
  { type: "event", name: "CallbackRequested", inputs: [
    { name: "key", type: "bytes32", indexed: true }, { name: "positionId", type: "uint256", indexed: true },
    { name: "destChain", type: "uint256", indexed: false }, { name: "destination", type: "address", indexed: false }, { name: "repayAmount", type: "uint256", indexed: false },
  ] },
  { type: "event", name: "SingleOriginIgnored", inputs: [
    { name: "key", type: "bytes32", indexed: true }, { name: "chainId", type: "uint256", indexed: false }, { name: "emitter", type: "address", indexed: false },
  ] },
] as const;

export const PSystemAbi = [
  { type: "function", name: "debt", stateMutability: "view", inputs: [{ name: "contract_", type: "address" }], outputs: [{ type: "uint256" }] },
] as const;

/** Default asset key for the demo position, matching what the beacons emit. */
export const DEMO_ASSET = "0xaaaebeba3810b1e6b70781f14b2d72c1cb89c0b2b320c43bb67ff79f562f5ff4" as const; // keccak("ETH")
