// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import {AbstractReactive} from "@reactive/src/base/AbstractReactive.sol";
import {ISystemContract} from "@reactive/src/interfaces/ISystemContract.sol";

/// @notice Observe two Lasna Cron100 ticks and request callbacks on Ethereum Sepolia.
/// @dev The Sepolia proxy needs overhead for accounting and payment, so 400,000 gas was insufficient.
contract CronToSepoliaReactiveV2 is AbstractReactive {
    address public constant LEGACY_CRON = 0x0000000000000000000000000000000000fffFfF;
    uint256 public constant CRON100_TOPIC = 0xb49937fb8970e19fd46d48f7e3fb00d659deac0347f79cd7cb542f0fc1503c70;
    uint256 public constant SEPOLIA_CHAIN_ID = 11155111;
    uint256 public constant MAX_TICKS = 2;
    uint64 public constant CALLBACK_GAS_LIMIT = 1_000_000;

    error NotOwner();
    error AlreadyStarted();
    error ZeroRecipient();
    error StillActive();
    error OutstandingDebt();
    error WithdrawalFailed();

    event CronTriggered(uint256 indexed cronBlock, uint256 count);
    event MonitoringStopped(uint256 count);

    address public immutable owner;
    address public recipient;
    uint256 public scheduled;
    bool public started;
    bool public active;

    constructor() payable {
        owner = msg.sender;
    }

    /// @notice Start only after the Sepolia callback contract has been deployed and funded.
    function start(address recipient_) external {
        if (msg.sender != owner) revert NotOwner();
        if (started) revert AlreadyStarted();
        if (recipient_ == address(0)) revert ZeroRecipient();
        recipient = recipient_;
        started = true;
        active = true;
        SYSTEM.subscribe(block.chainid, LEGACY_CRON, CRON100_TOPIC, REACTIVE_IGNORE, REACTIVE_IGNORE, REACTIVE_IGNORE);
    }

    function react(LogRecord calldata log_) external onlySystem {
        if (
            !active || log_.chainId != block.chainid || log_.contractAddress != LEGACY_CRON
                || log_.topic0 != CRON100_TOPIC || log_.opCode != 2 || log_.data.length != 0
        ) return;

        // Lasna Cron100 places the source block number in topic1.
        uint256 cronBlock = log_.topic1;
        scheduled += 1;
        emit CronTriggered(cronBlock, scheduled);

        if (scheduled == MAX_TICKS) _stop();

        bytes memory payload = abi.encodeWithSignature("onCron(address,uint256)", address(0), cronBlock);
        SYSTEM.requestCallbackV_1_0(
            ISystemContract.CallbackConfiguration_V_1_0({
                chainId: SEPOLIA_CHAIN_ID, recipient: recipient, gasLimit: CALLBACK_GAS_LIMIT, payload: payload
            })
        );
    }

    function stop() external {
        if (msg.sender != owner) revert NotOwner();
        _stop();
    }

    /// @notice Recover unused Lasna funds after the subscription stops and its debt is clear.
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
        emit MonitoringStopped(scheduled);
        SYSTEM.unsubscribe(block.chainid, LEGACY_CRON, CRON100_TOPIC, REACTIVE_IGNORE, REACTIVE_IGNORE, REACTIVE_IGNORE);
    }
}
