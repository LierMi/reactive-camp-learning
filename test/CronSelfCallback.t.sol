// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import {Test} from "forge-std/Test.sol";
import {IReactive} from "@reactive/src/interfaces/IReactive.sol";
import {ISystemContract} from "@reactive/src/interfaces/ISystemContract.sol";
import {AbstractPayer} from "@reactive/src/base/AbstractPayer.sol";
import {CronSelfCallback} from "../src/CronSelfCallback.sol";

contract CronRecordingSystem {
    uint256 public chainId;
    address public origin;
    uint256 public topic0;
    uint256 public topic1;
    uint256 public topic2;
    uint256 public topic3;
    bool public active;
    uint256 public unsubscribeCount;
    ISystemContract.CallbackConfiguration_V_1_0[] private requests;

    function subscribe(uint256 c, address a, uint256 t0, uint256 t1, uint256 t2, uint256 t3) external {
        chainId = c;
        origin = a;
        topic0 = t0;
        topic1 = t1;
        topic2 = t2;
        topic3 = t3;
        active = true;
    }

    function unsubscribe(uint256 c, address a, uint256 t0, uint256 t1, uint256 t2, uint256 t3) external {
        require(active, "not active");
        require(c == chainId && a == origin && t0 == topic0, "wrong source");
        require(t1 == topic1 && t2 == topic2 && t3 == topic3, "wrong topics");
        active = false;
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

contract CronSelfCallbackTest is Test {
    address internal constant SYSTEM = 0x8888888888888888888888888888888888888888;
    address internal constant LEGACY_CRON = 0x0000000000000000000000000000000000fffFfF;
    uint256 internal constant CRON100_TOPIC = 0xb49937fb8970e19fd46d48f7e3fb00d659deac0347f79cd7cb542f0fc1503c70;
    uint256 internal constant IGNORE = 0xa65f96fc951c35ead38878e0f0b7a3c744a6f5ccc1476b313353ce31712313ad;

    CronRecordingSystem internal system;
    CronSelfCallback internal cron;

    function setUp() public {
        vm.chainId(5318007);
        vm.etch(SYSTEM, address(new CronRecordingSystem()).code);
        system = CronRecordingSystem(payable(SYSTEM));
        vm.deal(address(this), 1 ether);
        cron = new CronSelfCallback{value: 0.3 ether}();
    }

    function test_constructorSubscribesToLasnaCron100() public view {
        assertEq(system.chainId(), 5318007);
        assertEq(system.origin(), LEGACY_CRON);
        assertEq(system.topic0(), CRON100_TOPIC);
        assertEq(system.topic1(), IGNORE);
        assertEq(system.topic2(), IGNORE);
        assertEq(system.topic3(), IGNORE);
        assertTrue(system.active());
        assertEq(address(cron).balance, 0.3 ether);
    }

    function test_threeTicksRequestCallbacksThenUnsubscribe() public {
        for (uint256 i = 1; i <= 3; i++) {
            vm.prank(SYSTEM);
            cron.react(cronRecord(i * 100));
        }

        assertEq(cron.scheduled(), 3);
        assertFalse(cron.active());
        assertFalse(system.active());
        assertEq(system.unsubscribeCount(), 1);
        assertEq(system.requestCount(), 3);

        ISystemContract.CallbackConfiguration_V_1_0 memory cfg = system.lastRequest();
        assertEq(cfg.chainId, 5318007);
        assertEq(cfg.recipient, address(cron));
        assertEq(keccak256(cfg.payload), keccak256(abi.encodeWithSignature("onCron(address,uint256)", address(0), 300)));
    }

    function test_callbackRunsInSeparateSystemCall() public {
        vm.prank(SYSTEM);
        cron.react(cronRecord(100));
        assertEq(cron.scheduled(), 1);
        assertEq(cron.completed(), 0);

        vm.prank(SYSTEM);
        cron.onCron(address(cron), 100);
        assertEq(cron.completed(), 1);
        assertEq(cron.lastCompletedBlock(), 100);
    }

    function test_directCallbackIsRejected() public {
        vm.expectRevert(abi.encodeWithSelector(AbstractPayer.NotAuthorized.selector, address(this), SYSTEM));
        cron.onCron(address(cron), 100);
    }

    function test_wrongReactiveAddressIsRejected() public {
        vm.prank(SYSTEM);
        vm.expectRevert();
        cron.onCron(address(0xBEEF), 100);
    }

    function test_ownerCanWithdrawAfterThirdCallback() public {
        for (uint256 i = 1; i <= 3; i++) {
            vm.prank(SYSTEM);
            cron.react(cronRecord(i * 100));
            vm.prank(SYSTEM);
            cron.onCron(address(cron), i * 100);
        }
        uint256 beforeBalance = address(this).balance;
        cron.withdraw();
        assertEq(address(this).balance, beforeBalance + 0.3 ether);
    }

    function cronRecord(uint256 blockNumber) internal pure returns (IReactive.LogRecord memory record) {
        record.chainId = 5318007;
        record.contractAddress = LEGACY_CRON;
        record.topic0 = CRON100_TOPIC;
        record.topic1 = blockNumber;
        record.opCode = 2;
        record.blockNumber = blockNumber;
    }

    receive() external payable {}
}
