// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import {AbstractReactive} from "@reactive/src/base/AbstractReactive.sol";

/// @notice Watches the deployer's Ping events from the existing Sepolia CampOrigin.
contract DynamicPingReactive is AbstractReactive {
    uint256 public constant SEPOLIA_CHAIN_ID = 11155111;
    address public constant ORIGIN = 0xf7A9a02b7f184be85D2B8a35F0Fe2de93d7AFf7f;
    uint256 public constant PING_TOPIC = uint256(keccak256("Ping(address,uint256)"));
    uint256 public constant MAX_EVENTS = 3;

    error NotOwner();
    error StillActive();
    error OutstandingDebt();
    error WithdrawalFailed();

    event PingObserved(uint256 indexed sourceTxHash, uint256 value, uint256 count);
    event MonitoringStopped(uint256 count);

    address public immutable owner;
    uint256 public seen;
    uint256 public lastValue;
    uint256 public lastTxHash;
    bool public active;

    constructor() payable {
        owner = msg.sender;
        active = true;
        SYSTEM.subscribe(
            SEPOLIA_CHAIN_ID, ORIGIN, PING_TOPIC, uint256(uint160(owner)), REACTIVE_IGNORE, REACTIVE_IGNORE
        );
    }

    function react(LogRecord calldata log_) external onlySystem {
        if (
            !active || log_.chainId != SEPOLIA_CHAIN_ID || log_.contractAddress != ORIGIN || log_.topic0 != PING_TOPIC
                || log_.topic1 != uint256(uint160(owner)) || log_.opCode != 2 || log_.data.length != 32
        ) return;

        uint256 value = abi.decode(log_.data, (uint256));
        seen += 1;
        lastValue = value;
        lastTxHash = log_.txHash;
        emit PingObserved(log_.txHash, value, seen);

        if (value == 0 || seen == MAX_EVENTS) _stop();
    }

    /// @notice Emergency stop controlled by the deployer.
    function stop() external {
        if (msg.sender != owner) revert NotOwner();
        _stop();
    }

    /// @notice Recover unused funds only after monitoring stops and all debt is paid.
    function withdraw() external {
        if (msg.sender != owner) revert NotOwner();
        if (active) revert StillActive();
        if (SYSTEM.debt(address(this)) != 0) revert OutstandingDebt();
        (bool success,) = payable(owner).call{value: address(this).balance}("");
        if (!success) revert WithdrawalFailed();
    }

    function _stop() internal {
        if (!active) return;
        active = false;
        emit MonitoringStopped(seen);
        SYSTEM.unsubscribe(
            SEPOLIA_CHAIN_ID, ORIGIN, PING_TOPIC, uint256(uint160(owner)), REACTIVE_IGNORE, REACTIVE_IGNORE
        );
    }
}
