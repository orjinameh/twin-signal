// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import {Vm} from "forge-std/Vm.sol";

/// @title CallbackFee
/// @notice Test-only helper that funds the reactive gate for a known number of
///         callback requests. `RecordSystemContract` charges the same per-gas fee
///         as the deployed system contract, so an underfunded test is a real
///         failure rather than a free pass.
///
///         Rate evidence: on Lasna a 1,000,000 gas callback billed 0.0163619
///         lREACT from `SYSTEM.pay()`, i.e. 16,361,900,000 wei per gas. The gate
///         rounds this up to 16,362,000,000 (see `DualOriginGate.callbackFeePerGas`).
library CallbackFee {
    uint256 internal constant FEE_PER_GAS = 16_362_000_000;
    uint256 internal constant DEFAULT_GAS_LIMIT = 1_000_000;
    address private constant VM_ADDRESS = address(uint160(uint256(keccak256("hevm cheat code"))));

    function perCallback(uint256 gasLimit) internal pure returns (uint256) {
        return gasLimit * FEE_PER_GAS;
    }

    /// @notice Give `gate` enough balance to dispatch `callbacks` callbacks.
    function fund(address payable gate, uint256 callbacks) internal {
        Vm(VM_ADDRESS).deal(gate, callbacks * perCallback(DEFAULT_GAS_LIMIT));
    }
}
