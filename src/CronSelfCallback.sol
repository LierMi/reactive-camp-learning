// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import {AbstractReactive} from "@reactive/src/base/AbstractReactive.sol";
import {ISystemContract} from "@reactive/src/interfaces/ISystemContract.sol";

/// @notice Runs a self-callback for three Lasna Cron100 ticks, then unsubscribes.
contract CronSelfCallback is AbstractReactive {
    address public constant LEGACY_CRON = 0x0000000000000000000000000000000000fffFfF;
    uint256 public constant CRON100_TOPIC = 0xb49937fb8970e19fd46d48f7e3fb00d659deac0347f79cd7cb542f0fc1503c70;
    uint256 public constant MAX_TICKS = 3;
    uint64 public constant CALLBACK_GAS_LIMIT = 500_000;

    error NotOwner();
    error WrongReactive();
    error UnexpectedCallback();
    error StillActive();
    error CallbackPending();
    error OutstandingDebt();
    error WithdrawalFailed();

    event CronTriggered(uint256 indexed cronBlock, uint256 count);
    event CronCallbackCompleted(uint256 indexed cronBlock, uint256 count);
    event MonitoringStopped(uint256 count);

    address public immutable owner;
    uint256 public scheduled;
    uint256 public completed;
    uint256 public lastScheduledBlock;
    uint256 public lastCompletedBlock;
    bool public active;

    constructor() payable {
        owner = msg.sender;
        active = true;
        SYSTEM.subscribe(block.chainid, LEGACY_CRON, CRON100_TOPIC, REACTIVE_IGNORE, REACTIVE_IGNORE, REACTIVE_IGNORE);
    }

    function react(LogRecord calldata log_) external onlySystem {
        if (
            !active || log_.chainId != block.chainid || log_.contractAddress != LEGACY_CRON
                || log_.topic0 != CRON100_TOPIC || log_.opCode != 2 || log_.data.length != 0
        ) return;

        // Current Lasna Cron100 logs place the block number in topic1 and leave data empty.
        uint256 cronBlock = log_.topic1;
        scheduled += 1;
        lastScheduledBlock = cronBlock;
        emit CronTriggered(cronBlock, scheduled);

        if (scheduled == MAX_TICKS) _stop();

        bytes memory payload = abi.encodeWithSignature("onCron(address,uint256)", address(0), cronBlock);
        SYSTEM.requestCallbackV_1_0(
            ISystemContract.CallbackConfiguration_V_1_0({
                chainId: block.chainid, recipient: address(this), gasLimit: CALLBACK_GAS_LIMIT, payload: payload
            })
        );
    }

    /// @notice The system injects this contract's address into the first parameter.
    function onCron(address reactive_, uint256 cronBlock_) external onlySystem {
        if (reactive_ != address(this)) revert WrongReactive();
        if (completed >= scheduled) revert UnexpectedCallback();
        completed += 1;
        lastCompletedBlock = cronBlock_;
        emit CronCallbackCompleted(cronBlock_, completed);
    }

    function stop() external {
        if (msg.sender != owner) revert NotOwner();
        _stop();
    }

    function withdraw() external {
        if (msg.sender != owner) revert NotOwner();
        if (active) revert StillActive();
        if (completed != scheduled) revert CallbackPending();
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
