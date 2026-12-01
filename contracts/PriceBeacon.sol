// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

/// @title PriceBeacon
/// @notice Controlled, real on-chain oracle emitter on Base Sepolia (origin A).
/// @dev    Hackathon testnet emitter. It emits *real* on-chain logs that anyone can
///         read back with eth_getLogs; it is not a price feed and is not trustless.
///         Honest labeling: "controlled emitter", not a production oracle. The whole
///         point of twin-signal is that a *single* such source cannot move money -
///         a second, independent chain must agree inside a freshness window.
contract PriceBeacon {
    /// @notice Correlation key + risk report consumed by the Reactive gate.
    /// @param asset Collateral asset identifier (bytes32).
    /// @param positionId Lending position on Base Sepolia.
    /// @param price Collateral price in debt-token units, 1e18 scale.
    /// @param collateral Collateral amount, 1e18 scale.
    /// @param debt Debt amount, 1e18 scale.
    /// @param timestamp block.timestamp at emission.
    /// @param danger Whether this report says the position is in danger.
    event PriceUpdated(
        bytes32 indexed asset,
        uint256 indexed positionId,
        uint256 price,
        uint256 collateral,
        uint256 debt,
        uint256 timestamp,
        bool danger
    );

    address public owner;

    /// @notice Last recorded price per asset (1e18 scale), readable on-chain.
    mapping(bytes32 => uint256) public lastPrice;

    /// @dev topic0 for `PriceUpdated`. Kept as a constant so off-chain tooling can verify.
    bytes32 public constant PRICE_UPDATED_SIG =
        keccak256("PriceUpdated(bytes32,uint256,uint256,uint256,uint256,uint256,bool)");

    error NotOwner();

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    constructor() {
        owner = msg.sender;
    }

    function transferOwnership(address newOwner) external onlyOwner {
        owner = newOwner;
    }

    /// @notice Set the recorded price without emitting a danger event.
    function setPrice(bytes32 asset, uint256 price) external onlyOwner {
        lastPrice[asset] = price;
    }

    /// @notice Emit a real `PriceUpdated` log. No mocks: the log lands on-chain.
    /// @param danger true when this origin independently reports danger.
    function emitPrice(bytes32 asset, uint256 positionId, uint256 price, uint256 collateral, uint256 debt, bool danger)
        external
        onlyOwner
    {
        lastPrice[asset] = price;
        emit PriceUpdated(asset, positionId, price, collateral, debt, block.timestamp, danger);
    }
}
