// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import {Test} from "forge-std/Test.sol";
import {IReactive} from "@reactive/src/interfaces/IReactive.sol";
import {AbstractPayer} from "@reactive/src/base/AbstractPayer.sol";
import {DynamicPingReactive} from "../src/DynamicPingReactive.sol";

contract DynamicPingSystem {
    uint256 public chainId;
    address public origin;
    uint256 public topic0;
    uint256 public topic1;
    uint256 public topic2;
    uint256 public topic3;
    bool public active;
    uint256 public unsubscribeCount;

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

    function debt(address) external pure returns (uint256) {
        return 0;
    }
    receive() external payable {}
}

contract DynamicPingReactiveTest is Test {
    address internal constant SYSTEM = 0x8888888888888888888888888888888888888888;
    address internal constant USER = address(0xBEEF);
    address internal constant ORIGIN = 0xf7A9a02b7f184be85D2B8a35F0Fe2de93d7AFf7f;
    uint256 internal constant TOPIC0 = uint256(keccak256("Ping(address,uint256)"));
    uint256 internal constant IGNORE = 0xa65f96fc951c35ead38878e0f0b7a3c744a6f5ccc1476b313353ce31712313ad;

    DynamicPingSystem internal system;
    DynamicPingReactive internal monitor;

    function setUp() public {
        vm.etch(SYSTEM, address(new DynamicPingSystem()).code);
        system = DynamicPingSystem(payable(SYSTEM));
        vm.deal(USER, 1 ether);
        vm.prank(USER);
        monitor = new DynamicPingReactive{value: 0.2 ether}();
    }

    function test_constructorSubscribesOnlyToOwnersPing() public view {
        assertEq(system.chainId(), 11155111);
        assertEq(system.origin(), ORIGIN);
        assertEq(system.topic0(), TOPIC0);
        assertEq(system.topic1(), uint256(uint160(USER)));
        assertEq(system.topic2(), IGNORE);
        assertEq(system.topic3(), IGNORE);
        assertTrue(system.active());
        assertEq(address(monitor).balance, 0.2 ether);
    }

    function test_zeroPingStopsAfterSecondTrigger() public {
        vm.prank(SYSTEM);
        monitor.react(pingRecord(123, 0x111));
        assertEq(monitor.seen(), 1);
        assertEq(monitor.lastValue(), 123);
        assertEq(monitor.lastTxHash(), 0x111);
        assertTrue(system.active());

        vm.prank(SYSTEM);
        monitor.react(pingRecord(0, 0x222));
        assertEq(monitor.seen(), 2);
        assertFalse(monitor.active());
        assertFalse(system.active());
        assertEq(system.unsubscribeCount(), 1);
    }

    function test_threeOrdinaryPingsReachHardLimit() public {
        for (uint256 i = 1; i <= 3; i++) {
            vm.prank(SYSTEM);
            monitor.react(pingRecord(i, i));
        }
        assertEq(monitor.seen(), 3);
        assertFalse(system.active());
        assertEq(system.unsubscribeCount(), 1);
    }

    function test_otherWalletPingIsIgnored() public {
        IReactive.LogRecord memory record = pingRecord(0, 0x333);
        record.topic1 = uint256(uint160(address(0xCAFE)));
        vm.prank(SYSTEM);
        monitor.react(record);
        assertEq(monitor.seen(), 0);
        assertTrue(system.active());
    }

    function test_reactOnlySystem() public {
        vm.prank(USER);
        vm.expectRevert(abi.encodeWithSelector(AbstractPayer.NotAuthorized.selector, USER, SYSTEM));
        monitor.react(pingRecord(123, 0x444));
    }

    function test_ownerCanStopAndWithdrawAfterDebtIsClear() public {
        vm.prank(USER);
        monitor.stop();
        assertFalse(system.active());
        uint256 beforeBalance = USER.balance;
        vm.prank(USER);
        monitor.withdraw();
        assertEq(USER.balance, beforeBalance + 0.2 ether);
    }

    function pingRecord(uint256 value, uint256 txHash) internal pure returns (IReactive.LogRecord memory record) {
        record.chainId = 11155111;
        record.contractAddress = ORIGIN;
        record.topic0 = TOPIC0;
        record.topic1 = uint256(uint160(USER));
        record.opCode = 2;
        record.data = abi.encode(value);
        record.txHash = txHash;
    }
}
