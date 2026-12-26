// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IMDPicks} from "../src/IMDPicks.sol";
import {IMDPicksFixture, PicksContext} from "./IMDPicksFixture.sol";

uint256 constant ACTOR_COUNT = 3;

/// @dev All recipients are in the actor set. The model starts with the specified mint
/// and uses only the requested operations to calculate balances and spending limits.
contract PicksHandler is PicksContext {
    IMDPicks private immutable token;
    address[ACTOR_COUNT] public actors;
    mapping(address => uint256) public expectedBalance;
    mapping(address => mapping(address => uint256)) public expectedAllowance;
    bool public unexpectedResult;

    constructor(IMDPicks token_) {
        token = token_;
        actors = [msg.sender, HOLDER, SPENDER];
        expectedBalance[msg.sender] = SUPPLY;
    }

    function transfer(uint256 fromId, uint256 toId, uint256 seed) external {
        address from = actors[fromId % ACTOR_COUNT];
        address to = actors[toId % ACTOR_COUNT];
        uint256 amount = _amount(seed, expectedBalance[from]);
        bool valid = amount <= expectedBalance[from];
        _call(from, abi.encodeCall(token.transfer, (to, amount)), valid);
        if (valid) _move(from, to, amount);
    }

    function approve(uint256 ownerId, uint256 spenderId, uint256 amount) public {
        address owner = actors[ownerId % ACTOR_COUNT];
        address spender = actors[spenderId % ACTOR_COUNT];
        _call(owner, abi.encodeCall(token.approve, (spender, amount)), true);
        expectedAllowance[owner][spender] = amount;
    }

    function revokeOrApproveMax(uint256 ownerId, uint256 spenderId, bool unlimited) external {
        approve(ownerId, spenderId, unlimited ? type(uint256).max : 0);
    }

    function transferFrom(uint256 spenderId, uint256 fromId, uint256 toId, uint256 seed) external {
        address spender = actors[spenderId % ACTOR_COUNT];
        address from = actors[fromId % ACTOR_COUNT];
        address to = actors[toId % ACTOR_COUNT];
        uint256 allowed = expectedAllowance[from][spender];
        uint256 limit = allowed < expectedBalance[from] ? allowed : expectedBalance[from];
        uint256 amount = _amount(seed, limit);
        _call(spender, abi.encodeCall(token.transferFrom, (from, to, amount)), amount <= limit);
        if (amount > limit) return;

        _move(from, to, amount);
        if (allowed != type(uint256).max) expectedAllowance[from][spender] -= amount;
    }

    function _move(address from, address to, uint256 amount) private {
        expectedBalance[from] -= amount;
        expectedBalance[to] += amount;
    }

    // Keep small inputs and regularly try the full available amount and one unit too much.
    // The limit is capped by a balance, even when the approval is unlimited.
    function _amount(uint256 seed, uint256 limit) private pure returns (uint256) {
        if (seed <= limit) return seed;
        if (seed % 4 == 0) return limit;
        if (seed % 4 == 1) return limit + 1;
        return seed % (limit + 1);
    }

    // A reverting handler can be discarded by Forge. Keep unexpected outcomes visible
    // to the invariant, including a false return in place of a successful transfer.
    function _call(address caller, bytes memory data, bool valid) private {
        vm.prank(caller);
        (bool ok, bytes memory result) = address(token).call(data);
        if (ok != valid || (ok && keccak256(result) != keccak256(abi.encode(true)))) {
            unexpectedResult = true;
        }
    }
}

/// forge-config: default.invariant.runs = 256
/// forge-config: default.invariant.depth = 64
contract IMDPicksInvariantTest is IMDPicksFixture {
    PicksHandler private handler;

    function setUp() public override {
        super.setUp();
        handler = new PicksHandler(token);
        handler.transfer(0, 1, SUPPLY / 3);
        handler.transfer(0, 2, SUPPLY / 3);
        handler.approve(1, 2, SUPPLY / 6);
        handler.approve(2, 0, type(uint256).max);
    }

    // Foundry should drive all token mutations through the model.
    function targetContracts() external view returns (address[] memory targets) {
        targets = new address[](1);
        targets[0] = address(handler);
    }

    function invariant_fixedSupplyAndExactBalances() public view {
        require(!handler.unexpectedResult(), "unexpected success, revert or return data");
        assert(token.totalSupply() == SUPPLY);
        assert(token.balanceOf(address(0)) == 0);
        uint256 sum;
        for (uint256 i; i < ACTOR_COUNT; ++i) {
            address actor = handler.actors(i);
            uint256 balance = token.balanceOf(actor);
            assert(balance == handler.expectedBalance(actor));
            sum += balance;
        }
        assert(sum == SUPPLY);
    }

    function invariant_eachAllowanceMatchesItsOwnApprovalsAndSpends() public view {
        require(!handler.unexpectedResult(), "unexpected success, revert or return data");
        for (uint256 i; i < ACTOR_COUNT; ++i) {
            address owner = handler.actors(i);
            for (uint256 j; j < ACTOR_COUNT; ++j) {
                address spender = handler.actors(j);
                assert(token.allowance(owner, spender) == handler.expectedAllowance(owner, spender));
            }
        }
    }

    // Each holder must still be able to move its entire balance after any sequence.
    function afterInvariant() public {
        address recipient = address(handler);
        for (uint256 i; i < ACTOR_COUNT; ++i) {
            address holder = handler.actors(i);
            uint256 amount = token.balanceOf(holder);
            vm.prank(holder);
            assert(token.transfer(recipient, amount));
            assert(token.balanceOf(holder) == 0);
        }
        assert(token.balanceOf(recipient) == SUPPLY);
        assert(token.totalSupply() == SUPPLY);
    }
}
