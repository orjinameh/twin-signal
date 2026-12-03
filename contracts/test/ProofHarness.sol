// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import {IPositionVault} from "../RescueGate.sol";

/// @title ProofHarness
/// @notice Test-only destination target for the invariant suite.
///
/// @dev    `RescueGate` never prices anything itself: it asks its vault how much
///         debt must be repaid to reach the target health factor and then applies
///         its caps. To exercise that whole surface (min(needed, cap, allowance,
///         daily cap), HF convergence, debt accounting) the vault must be
///         price-driven, exactly like `PositionVault`.
///
///         `PositionVault` reads one global price per asset from `PriceBeacon`.
///         The harness gives each position its own price so a single test can
///         hold an honest position and a manipulated one at the same time.
///
///         Convention (identical to `PositionVault`):
///           collateral, debt, allowance : token amounts, 1e18 = one unit
///           price                       : ratio, 1.0 == 1e18
///           pricedCollateral            : collateral * price / 1e18
///           HF                          : pricedCollateral * 1e18 / debt
///           needed                      : debt - pricedCollateral * 1e18 / 1.2e18
///
///         Writes only `rescueAllowance` and `debt`, only from the rescue gate.
///         Never deployed.
contract ProofHarness is IPositionVault {
    uint256 internal constant WAD = 1e18;
    uint256 internal constant TARGET_HF = 1.2e18;

    struct Position {
        address owner;
        uint256 collateral;
        uint256 debt;
        uint256 rescueAllowance;
        uint256 price;
    }

    mapping(uint256 => Position) internal _positions;
    uint256 public nextPositionId = 1;

    address public gate;

    error NotRescueGate();
    error UnknownPosition();
    error InsufficientRescueAllowance();

    function setGate(address gate_) external {
        gate = gate_;
    }

    function open(uint256 collateral, uint256 debt, uint256 price) external returns (uint256 id) {
        id = nextPositionId++;
        _positions[id] = Position({owner: msg.sender, collateral: collateral, debt: debt, rescueAllowance: 0, price: price});
    }

    function setPrice(uint256 positionId, uint256 price) external {
        _positions[positionId].price = price;
    }

    function fund(uint256 positionId) external payable {
        _positions[positionId].rescueAllowance += msg.value;
    }

    function repayFromRescue(uint256 positionId, uint256 amount) external {
        if (msg.sender != gate) revert NotRescueGate();
        Position storage p = _positions[positionId];
        if (p.owner == address(0)) revert UnknownPosition();
        if (amount > p.rescueAllowance) revert InsufficientRescueAllowance();
        uint256 pay = amount > p.debt ? p.debt : amount;
        p.rescueAllowance -= pay;
        p.debt -= pay;
    }

    function neededToReachTargetHF(uint256 positionId) public view returns (uint256) {
        Position storage p = _positions[positionId];
        if (p.owner == address(0)) revert UnknownPosition();
        if (p.price == 0) return 0;
        uint256 priced = (p.collateral * p.price) / WAD;
        uint256 debtAfter = (priced * WAD) / TARGET_HF;
        if (debtAfter >= p.debt) return 0;
        return p.debt - debtAfter;
    }

    function healthFactor(uint256 positionId) public view returns (uint256) {
        Position storage p = _positions[positionId];
        if (p.owner == address(0)) revert UnknownPosition();
        if (p.debt == 0) return type(uint256).max;
        if (p.price == 0) return 0;
        uint256 priced = (p.collateral * p.price) / WAD;
        return (priced * WAD) / p.debt;
    }

    function debtOf(uint256 positionId) external view returns (uint256) {
        return _positions[positionId].debt;
    }

    function collateralOf(uint256 positionId) external view returns (uint256) {
        return _positions[positionId].collateral;
    }

    function rescueAllowanceOf(uint256 positionId) external view returns (uint256) {
        return _positions[positionId].rescueAllowance;
    }

    function priceOf(uint256 positionId) external view returns (uint256) {
        return _positions[positionId].price;
    }

    function ownerOf(uint256 positionId) external view returns (address) {
        return _positions[positionId].owner;
    }
}
