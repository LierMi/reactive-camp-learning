// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import {IPayable} from "@reactive/src/interfaces/IPayable.sol";
import {AbstractCallback} from "@reactive/src/base/AbstractCallback.sol";

/// @notice Receive authenticated Cron100 callbacks on Ethereum Sepolia.
contract CronSepoliaCallback is AbstractCallback {
    error NotOwner();
    error OutstandingDebt();
    error WithdrawalFailed();

    event CronCompleted(address indexed reactive, uint256 indexed cronBlock, uint256 count);

    address public immutable owner;
    uint256 public count;
    uint256 public lastCronBlock;

    constructor(IPayable proxy_, address reactive_) payable AbstractCallback(proxy_, reactive_) {
        owner = msg.sender;
    }

    function onCron(address reactive_, uint256 cronBlock_)
        external
        onlyServiceProvider
        onlyCallbackSender(reactive_)
    {
        count += 1;
        lastCronBlock = cronBlock_;
        emit CronCompleted(reactive_, cronBlock_, count);
    }

    /// @notice Withdraw unused Sepolia ETH after callbacks finish or if the run is abandoned.
    function withdraw(uint256 amount_) external {
        if (msg.sender != owner) revert NotOwner();
        if (_SERVICE_PROVIDER.debt(address(this)) != 0) revert OutstandingDebt();
        (bool success,) = payable(owner).call{value: amount_}("");
        if (!success) revert WithdrawalFailed();
    }
}
