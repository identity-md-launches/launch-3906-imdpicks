// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IMDPicks} from "../src/IMDPicks.sol";

interface Vm {
    struct Log {
        bytes32[] topics;
        bytes data;
        address emitter;
    }

    function prank(address sender) external;
    function expectRevert(bytes calldata reason) external;
    function expectEmit(bool topic1, bool topic2, bool topic3, bool data, uint64 count) external;
    function recordLogs() external;
    function getRecordedLogs() external returns (Log[] memory);
}

abstract contract PicksContext {
    Vm internal constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));
    uint256 internal constant SUPPLY = 1_000_000_000 * 1e18;
    address internal constant HOLDER = address(0xA11CE);
    address internal constant SPENDER = address(0xB0B);
    address internal constant DISTRIBUTOR = address(0xD157);
    address internal constant POOL_MANAGER = address(0x9001);
}

abstract contract IMDPicksFixture is PicksContext {
    IMDPicks internal token;

    function setUp() public virtual {
        token = new IMDPicks();
    }
}
