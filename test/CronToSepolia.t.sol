// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import {Test} from "forge-std/Test.sol";
import {IReactive} from "@reactive/src/interfaces/IReactive.sol";
import {ISystemContract} from "@reactive/src/interfaces/ISystemContract.sol";
import {AbstractPayer} from "@reactive/src/base/AbstractPayer.sol";
import {AbstractCallback} from "@reactive/src/base/AbstractCallback.sol";
import {IPayable} from "@reactive/src/interfaces/IPayable.sol";
import {CronToSepoliaReactive} from "../src/CronToSepoliaReactive.sol";
import {CronToSepoliaReactiveV2} from "../src/CronToSepoliaReactiveV2.sol";
import {CronSepoliaCallback} from "../src/CronSepoliaCallback.sol";

contract CronTestSystem {
    bool public subscribed;
    uint256 public subscribeCount;
    uint256 public unsubscribeCount;
    uint256 public originChain;
    address public originContract;
    uint256 public topic0;
    uint256 public topic1;
    uint256 public topic2;
    uint256 public topic3;
    ISystemContract.CallbackConfiguration_V_1_0[] private requests;

    function subscribe(uint256 chain, address origin, uint256 t0, uint256 t1, uint256 t2, uint256 t3) external {
        subscribed = true;
        subscribeCount += 1;
        originChain = chain;
        originContract = origin;
        topic0 = t0;
        topic1 = t1;
        topic2 = t2;
        topic3 = t3;
    }

    function unsubscribe(uint256 chain, address origin, uint256 t0, uint256 t1, uint256 t2, uint256 t3) external {
        require(subscribed && chain == originChain && origin == originContract, "wrong subscription");
        require(t0 == topic0 && t1 == topic1 && t2 == topic2 && t3 == topic3, "wrong topics");
        subscribed = false;
        unsubscribeCount += 1;
    }

    function requestCallbackV_1_0(ISystemContract.CallbackConfiguration_V_1_0 memory cfg) external {
        requests.push(cfg);
    }

    function requestCount() external view returns (uint256) {
        return requests.length;
    }

    function lastRequest() external view returns (ISystemContract.CallbackConfiguration_V_1_0 memory) {
        return requests[requests.length - 1];
    }

    function debt(address) external pure returns (uint256) {
        return 0;
    }

    receive() external payable {}
}

contract CronToSepoliaTest is Test {
    address internal constant SYSTEM = 0x8888888888888888888888888888888888888888;
    address internal constant PROXY = 0xAa14d9Cd0f788Ca23d11805986C1d8bd035D23b4;
    address internal constant LEGACY_CRON = 0x0000000000000000000000000000000000fffFfF;
    uint256 internal constant TOPIC = 0xb49937fb8970e19fd46d48f7e3fb00d659deac0347f79cd7cb542f0fc1503c70;
    uint256 internal constant IGNORE = 0xa65f96fc951c35ead38878e0f0b7a3c744a6f5ccc1476b313353ce31712313ad;

    CronTestSystem internal system;
    CronToSepoliaReactive internal cron;
    CronSepoliaCallback internal callback;

    function setUp() public {
        vm.chainId(5318007);
        vm.etch(SYSTEM, address(new CronTestSystem()).code);
        system = CronTestSystem(payable(SYSTEM));
        vm.deal(address(this), 1 ether);
        cron = new CronToSepoliaReactive{value: 0.15 ether}();

        vm.chainId(11155111);
        vm.etch(PROXY, address(new CronTestSystem()).code);
        callback = new CronSepoliaCallback{value: 0.01 ether}(IPayable(payable(PROXY)), address(cron));
        vm.chainId(5318007);
    }

    function test_startsOnlyAfterCallbackIsReady() public {
        assertFalse(system.subscribed());
        assertEq(address(cron).balance, 0.15 ether);

        cron.start(address(callback));
        assertTrue(system.subscribed());
        assertEq(system.subscribeCount(), 1);
        assertEq(system.originChain(), 5318007);
        assertEq(system.originContract(), LEGACY_CRON);
        assertEq(system.topic0(), TOPIC);
        assertEq(system.topic1(), IGNORE);
        assertEq(system.topic2(), IGNORE);
        assertEq(system.topic3(), IGNORE);
        assertEq(cron.recipient(), address(callback));

        vm.expectRevert(CronToSepoliaReactive.AlreadyStarted.selector);
        cron.start(address(callback));
    }

    function test_twoTicksRequestSepoliaCallbacksThenStop() public {
        cron.start(address(callback));
        for (uint256 i = 1; i <= 2; i++) {
            vm.prank(SYSTEM);
            cron.react(cronRecord(i * 100));
        }

        assertEq(cron.scheduled(), 2);
        assertFalse(cron.active());
        assertFalse(system.subscribed());
        assertEq(system.unsubscribeCount(), 1);
        assertEq(system.requestCount(), 2);

        ISystemContract.CallbackConfiguration_V_1_0 memory cfg = system.lastRequest();
        assertEq(cfg.chainId, 11155111);
        assertEq(cfg.recipient, address(callback));
        assertEq(cfg.gasLimit, 400_000);
        assertEq(cfg.payload, abi.encodeWithSignature("onCron(address,uint256)", address(0), 200));

        vm.prank(SYSTEM);
        cron.react(cronRecord(300));
        assertEq(system.requestCount(), 2);
    }

    function test_unexpectedCronLogIsIgnored() public {
        cron.start(address(callback));
        IReactive.LogRecord memory record = cronRecord(100);
        record.contractAddress = address(0xBEEF);
        vm.prank(SYSTEM);
        cron.react(record);
        assertEq(cron.scheduled(), 0);
        assertEq(system.requestCount(), 0);
    }

    function test_directReactIsRejected() public {
        vm.expectRevert(abi.encodeWithSelector(AbstractPayer.NotAuthorized.selector, address(this), SYSTEM));
        cron.react(cronRecord(100));
    }

    function test_ownerCanWithdrawAfterStopWithoutWaitingForRelayer() public {
        cron.start(address(callback));
        vm.prank(SYSTEM);
        cron.react(cronRecord(100));
        cron.stop();
        uint256 beforeBalance = address(this).balance;
        cron.withdraw();
        assertEq(address(this).balance, beforeBalance + 0.15 ether);
    }

    function test_onlyProxyWithCorrectReactiveAddressCanCompleteCallback() public {
        vm.chainId(11155111);
        vm.expectRevert(abi.encodeWithSelector(AbstractPayer.NotAuthorized.selector, address(this), PROXY));
        callback.onCron(address(cron), 100);

        vm.prank(PROXY);
        vm.expectRevert(abi.encodeWithSelector(AbstractCallback.CallbackNotAuthorized.selector, address(0xBEEF), address(cron)));
        callback.onCron(address(0xBEEF), 100);

        vm.prank(PROXY);
        callback.onCron(address(cron), 100);
        assertEq(callback.count(), 1);
        assertEq(callback.lastCronBlock(), 100);
    }

    function test_ownerCanRecoverUnusedSepoliaFunds() public {
        vm.chainId(11155111);
        uint256 beforeBalance = address(this).balance;
        callback.withdraw(0.01 ether);
        assertEq(address(callback).balance, 0);
        assertEq(address(this).balance, beforeBalance + 0.01 ether);
    }

    function cronRecord(uint256 blockNumber) internal pure returns (IReactive.LogRecord memory record) {
        record.chainId = 5318007;
        record.contractAddress = LEGACY_CRON;
        record.topic0 = TOPIC;
        record.topic1 = blockNumber;
        record.opCode = 2;
        record.blockNumber = blockNumber;
    }

    receive() external payable {}
}

contract CronToSepoliaV2Test is Test {
    address internal constant SYSTEM = 0x8888888888888888888888888888888888888888;
    address internal constant PROXY = 0xAa14d9Cd0f788Ca23d11805986C1d8bd035D23b4;

    function test_twoCronTicksRequestCallbacksWithSepoliaProxyHeadroom() public {
        vm.chainId(5318007);
        vm.etch(SYSTEM, address(new CronTestSystem()).code);
        CronTestSystem system = CronTestSystem(payable(SYSTEM));
        vm.deal(address(this), 1 ether);
        CronToSepoliaReactiveV2 cron = new CronToSepoliaReactiveV2{value: 0.1 ether}();

        vm.chainId(11155111);
        vm.etch(PROXY, address(new CronTestSystem()).code);
        CronSepoliaCallback callback =
            new CronSepoliaCallback{value: 0.01 ether}(IPayable(payable(PROXY)), address(cron));
        vm.chainId(5318007);

        cron.start(address(callback));
        for (uint256 i = 1; i <= 2; i++) {
            IReactive.LogRecord memory record;
            record.chainId = 5318007;
            record.contractAddress = cron.LEGACY_CRON();
            record.topic0 = cron.CRON100_TOPIC();
            record.topic1 = i * 100;
            record.opCode = 2;
            vm.prank(SYSTEM);
            cron.react(record);
        }

        assertEq(cron.scheduled(), 2);
        assertFalse(cron.active());
        assertFalse(system.subscribed());
        assertEq(system.unsubscribeCount(), 1);
        assertEq(system.requestCount(), 2);
        ISystemContract.CallbackConfiguration_V_1_0 memory cfg = system.lastRequest();
        assertEq(cfg.chainId, 11155111);
        assertEq(cfg.recipient, address(callback));
        assertEq(cfg.gasLimit, 1_000_000);

        vm.chainId(11155111);
        vm.prank(PROXY);
        callback.onCron(address(cron), 200);
        assertEq(callback.count(), 1);
    }
}
