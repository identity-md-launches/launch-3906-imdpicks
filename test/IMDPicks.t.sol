// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IMDPicks} from "../src/IMDPicks.sol";
import {IERC20} from "../lib/openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";
import {IERC20Errors} from "../lib/openzeppelin-contracts/contracts/interfaces/draft-IERC6093.sol";
import {IMDPicksFixture, Vm} from "./IMDPicksFixture.sol";

/// forge-config: default.fuzz.runs = 1000
contract IMDPicksTest is IMDPicksFixture {
    function testMetadataAndInitialBalances() public view {
        assert(keccak256(bytes(token.name())) == keccak256("IMDPicks"));
        assert(keccak256(bytes(token.symbol())) == keccak256("PICKS"));
        assert(token.decimals() == 18);
        assert(token.totalSupply() == SUPPLY);
        assert(token.balanceOf(address(this)) == SUPPLY);
        assert(token.balanceOf(address(token)) == 0);
    }

    function testCreate2MintsOnceToTheDeployingContract() public {
        vm.expectEmit(true, true, false, true, 1);
        emit IERC20.Transfer(address(0), address(this), SUPPLY);
        IMDPicks created = new IMDPicks{salt: keccak256("PICKS")}();

        assert(created.totalSupply() == SUPPLY);
        assert(created.balanceOf(address(this)) == SUPPLY);
    }

    function testDifferentDeployerReceivesExactlyOneMint() public {
        vm.recordLogs();
        vm.prank(HOLDER);
        IMDPicks created = new IMDPicks();
        Vm.Log[] memory logs = vm.getRecordedLogs();
        uint256 transfers;
        for (uint256 i; i < logs.length; ++i) {
            Vm.Log memory entry = logs[i];
            if (
                entry.emitter != address(created) || entry.topics.length == 0
                    || entry.topics[0] != IERC20.Transfer.selector
            ) {
                continue;
            }
            ++transfers;
            assert(entry.topics.length == 3);
            assert(entry.topics[1] == bytes32(0));
            assert(entry.topics[2] == bytes32(uint256(uint160(HOLDER))));
            assert(abi.decode(entry.data, (uint256)) == SUPPLY);
        }
        assert(transfers == 1);
        assert(created.totalSupply() == SUPPLY);
        assert(created.balanceOf(HOLDER) == SUPPLY);
        assert(created.balanceOf(address(this)) == 0);
    }

    function testDeployerCannotMintAgain() public {
        (bool success,) = address(token).call(abi.encodeWithSignature("mint(address,uint256)", HOLDER, 1));
        assert(!success);
        assert(token.balanceOf(HOLDER) == 0);
        assert(token.totalSupply() == SUPPLY);
    }

    function testDistributionClaimAndPoolTransfersDeliverExactAmounts() public {
        uint256 share = SUPPLY / 10;
        uint256 seed = 8 * share;
        address requester = 0xBB85C1b7540d9e7b56F7a595FC1ff7Dd07Cb0823;

        assert(token.transfer(DISTRIBUTOR, share));
        assert(token.transfer(POOL_MANAGER, seed));
        assert(token.transfer(requester, share));
        assert(token.balanceOf(address(this)) == 0);
        assert(token.balanceOf(requester) == share);
        assert(token.balanceOf(DISTRIBUTOR) == share);
        assert(token.balanceOf(POOL_MANAGER) == seed);

        vm.prank(DISTRIBUTOR);
        assert(token.transfer(HOLDER, share));
        assert(token.balanceOf(DISTRIBUTOR) == 0);
        assert(token.balanceOf(HOLDER) == share);

        uint256 trade = 1e18 + 1;
        vm.prank(POOL_MANAGER);
        assert(token.transfer(HOLDER, trade));
        assert(token.balanceOf(HOLDER) == share + trade);
        vm.prank(HOLDER);
        assert(token.transfer(POOL_MANAGER, trade));
        assert(token.balanceOf(HOLDER) == share);
        assert(token.balanceOf(POOL_MANAGER) == seed);
        assert(token.totalSupply() == SUPPLY);
    }

    function testZeroAndSelfTransfersPreserveBalances() public {
        vm.expectEmit(true, true, false, true, 1);
        emit IERC20.Transfer(address(this), HOLDER, 0);
        assert(token.transfer(HOLDER, 0));
        assert(token.transfer(address(this), SUPPLY));
        assert(token.balanceOf(HOLDER) == 0);
        assert(token.balanceOf(address(this)) == SUPPLY);
    }

    function testFuzzHolderCanReturnExactBalanceButCannotOverdraw(uint256 amount) public {
        amount = amount % (SUPPLY + 1);
        assert(token.transfer(HOLDER, amount));
        vm.expectRevert(
            abi.encodeWithSelector(IERC20Errors.ERC20InsufficientBalance.selector, HOLDER, amount, amount + 1)
        );
        vm.prank(HOLDER);
        token.transfer(address(this), amount + 1);
        assert(token.balanceOf(HOLDER) == amount);
        assert(token.balanceOf(address(this)) == SUPPLY - amount);

        vm.prank(HOLDER);
        assert(token.transfer(address(this), amount));
        assert(token.balanceOf(HOLDER) == 0);
        assert(token.balanceOf(address(this)) == SUPPLY);
        assert(token.totalSupply() == SUPPLY);
    }

    function testFuzzDelegatedTransferConservesSupply(uint256 limit, uint256 amount) public {
        limit = limit % (SUPPLY + 1);
        amount = amount % (limit + 1);
        vm.expectEmit(true, true, false, true, 1);
        emit IERC20.Approval(address(this), SPENDER, limit);
        assert(token.approve(SPENDER, limit));

        vm.expectEmit(true, true, false, true, 1);
        emit IERC20.Transfer(address(this), HOLDER, amount);
        vm.prank(SPENDER);
        assert(token.transferFrom(address(this), HOLDER, amount));
        assert(token.allowance(address(this), SPENDER) == limit - amount);
        assert(token.balanceOf(address(this)) == SUPPLY - amount);
        assert(token.balanceOf(HOLDER) == amount);
        assert(token.balanceOf(SPENDER) == 0);
        assert(token.totalSupply() == SUPPLY);
    }

    function testUnlimitedApprovalCanBeRevoked() public {
        assert(token.approve(SPENDER, type(uint256).max));
        vm.prank(SPENDER);
        assert(token.transferFrom(address(this), HOLDER, 1));
        assert(token.allowance(address(this), SPENDER) == type(uint256).max);
        assert(token.approve(SPENDER, 0));
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, SPENDER, 0, 1));
        vm.prank(SPENDER);
        token.transferFrom(address(this), HOLDER, 1);
        assert(token.balanceOf(HOLDER) == 1);
    }

    function testDeployerCannotSpendHolderBalanceWithoutApproval() public {
        assert(token.transfer(HOLDER, 1));
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, address(this), 0, 1));
        token.transferFrom(HOLDER, address(this), 1);
        assert(token.balanceOf(HOLDER) == 1);
    }

    function testOverspendingAllowanceRevertsWithoutDebiting() public {
        assert(token.approve(SPENDER, 9));
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, SPENDER, 9, 10));
        vm.prank(SPENDER);
        token.transferFrom(address(this), HOLDER, 10);
        assert(token.allowance(address(this), SPENDER) == 9);
        assert(token.balanceOf(address(this)) == SUPPLY);
    }

    function testInsufficientBalanceRollsBackAllowance() public {
        assert(token.approve(SPENDER, SUPPLY + 1));
        vm.expectRevert(
            abi.encodeWithSelector(IERC20Errors.ERC20InsufficientBalance.selector, address(this), SUPPLY, SUPPLY + 1)
        );
        vm.prank(SPENDER);
        token.transferFrom(address(this), HOLDER, SUPPLY + 1);
        assert(token.allowance(address(this), SPENDER) == SUPPLY + 1);
        assert(token.balanceOf(address(this)) == SUPPLY);
        assert(token.balanceOf(HOLDER) == 0);
    }

    function testZeroReceiverAndSpenderRevert() public {
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InvalidReceiver.selector, address(0)));
        token.transfer(address(0), 1);
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InvalidSpender.selector, address(0)));
        token.approve(address(0), 1);
        assert(token.totalSupply() == SUPPLY);
        assert(token.balanceOf(address(this)) == SUPPLY);
    }

    function testHoldingTheEntireSupplyDoesNotConferMintOrBurnRights() public {
        assert(token.transfer(HOLDER, SUPPLY));
        vm.prank(HOLDER);
        (bool minted,) = address(token).call(abi.encodeWithSignature("mint(address,uint256)", HOLDER, 1));
        assert(!minted);
        vm.prank(HOLDER);
        (bool burned,) = address(token).call(abi.encodeWithSignature("burn(uint256)", 1));
        assert(!burned);
        assert(token.balanceOf(HOLDER) == SUPPLY);
        assert(token.totalSupply() == SUPPLY);
    }

    function testZeroSenderCannotMintByTransferOrGrantApproval() public {
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InvalidSender.selector, address(0)));
        vm.prank(address(0));
        token.transfer(HOLDER, 1);
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InvalidApprover.selector, address(0)));
        vm.prank(address(0));
        token.approve(SPENDER, 1);
        assert(token.allowance(address(0), SPENDER) == 0);
        assert(token.balanceOf(HOLDER) == 0);
        assert(token.totalSupply() == SUPPLY);
    }

    function testSelfTransferStillChecksTheBalance() public {
        vm.expectRevert(
            abi.encodeWithSelector(IERC20Errors.ERC20InsufficientBalance.selector, address(this), SUPPLY, SUPPLY + 1)
        );
        token.transfer(address(this), SUPPLY + 1);
        assert(token.balanceOf(address(this)) == SUPPLY);
        assert(token.totalSupply() == SUPPLY);
    }

    function testZeroAmountStillRequiresValidRecipientAndSpender() public {
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InvalidReceiver.selector, address(0)));
        token.transfer(address(0), 0);
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InvalidReceiver.selector, address(0)));
        vm.prank(SPENDER);
        token.transferFrom(HOLDER, address(0), 0);
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InvalidSpender.selector, address(0)));
        token.approve(address(0), 0);
        assert(token.balanceOf(address(0)) == 0);
        assert(token.allowance(address(this), address(0)) == 0);
    }
}

contract IMDPicksDelegationTest is IMDPicksFixture {
    function testZeroTransferFromEmitsEvenWithoutBalanceOrAllowance() public {
        vm.expectEmit(true, true, false, true, 1);
        emit IERC20.Transfer(HOLDER, SPENDER, 0);
        vm.prank(SPENDER);
        assert(token.transferFrom(HOLDER, SPENDER, 0));
        assert(token.allowance(HOLDER, SPENDER) == 0);
        assert(token.balanceOf(HOLDER) == 0);
        assert(token.balanceOf(SPENDER) == 0);
    }

    function testInvalidRecipientLeavesFullAllowanceUsable() public {
        assert(token.approve(SPENDER, SUPPLY));
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InvalidReceiver.selector, address(0)));
        vm.prank(SPENDER);
        token.transferFrom(address(this), address(0), SUPPLY);
        assert(token.allowance(address(this), SPENDER) == SUPPLY);
        assert(token.balanceOf(address(this)) == SUPPLY);
        assert(token.balanceOf(address(0)) == 0);
        assert(token.totalSupply() == SUPPLY);

        vm.prank(SPENDER);
        assert(token.transferFrom(address(this), HOLDER, SUPPLY));
        assert(token.allowance(address(this), SPENDER) == 0);
        assert(token.balanceOf(HOLDER) == SUPPLY);
        assert(token.balanceOf(address(this)) == 0);
    }

    function testDelegatedSelfTransferConsumesAllowanceOnce() public {
        assert(token.approve(SPENDER, 1));
        vm.expectEmit(true, true, false, true, 1);
        emit IERC20.Transfer(address(this), address(this), 1);
        vm.prank(SPENDER);
        assert(token.transferFrom(address(this), address(this), 1));
        assert(token.allowance(address(this), SPENDER) == 0);
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, SPENDER, 0, 1));
        vm.prank(SPENDER);
        token.transferFrom(address(this), SPENDER, 1);
        assert(token.balanceOf(address(this)) == SUPPLY);
        assert(token.balanceOf(SPENDER) == 0);
    }

    function testOnlyMaxUintIsUnlimitedAndBalanceStillApplies() public {
        uint256 max = type(uint256).max;
        assert(token.approve(SPENDER, max));
        vm.expectRevert(
            abi.encodeWithSelector(IERC20Errors.ERC20InsufficientBalance.selector, address(this), SUPPLY, max)
        );
        vm.prank(SPENDER);
        token.transferFrom(address(this), HOLDER, max);
        assert(token.allowance(address(this), SPENDER) == max);
        assert(token.balanceOf(HOLDER) == 0);

        assert(token.approve(SPENDER, max - 1));
        vm.prank(SPENDER);
        assert(token.transferFrom(address(this), HOLDER, SUPPLY));
        assert(token.allowance(address(this), SPENDER) == max - 1 - SUPPLY);
        assert(token.balanceOf(HOLDER) == SUPPLY);
        assert(token.balanceOf(address(this)) == 0);
    }

    function testAllowanceRequiresMatchingOwnerAndSpender() public {
        assert(token.transfer(HOLDER, 1));
        assert(token.approve(SPENDER, 1));
        vm.prank(HOLDER);
        assert(token.approve(DISTRIBUTOR, 1));

        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, SPENDER, 0, 1));
        vm.prank(SPENDER);
        token.transferFrom(HOLDER, SPENDER, 1);
        assert(token.allowance(HOLDER, DISTRIBUTOR) == 1);
        assert(token.balanceOf(HOLDER) == 1);
        vm.prank(DISTRIBUTOR);
        assert(token.transferFrom(HOLDER, SPENDER, 1));
        assert(token.allowance(HOLDER, DISTRIBUTOR) == 0);
        assert(token.allowance(address(this), SPENDER) == 1);
        assert(token.balanceOf(SPENDER) == 1);
    }

    /// forge-config: default.fuzz.runs = 1000
    function testFuzzReplacementApprovalCapsCumulativeSpend(uint256 limit, uint256 first) public {
        // Two nonzero spends, with enough balance for the over-limit attempt to succeed
        // if the replacement approval or the first debit was ignored.
        limit = 2 + limit % (SUPPLY - 2);
        first = 1 + first % (limit - 1);
        uint256 remaining = limit - first;
        assert(token.approve(SPENDER, type(uint256).max));
        vm.expectEmit(true, true, false, true, 1);
        emit IERC20.Approval(address(this), SPENDER, limit);
        assert(token.approve(SPENDER, limit));

        vm.prank(SPENDER);
        assert(token.transferFrom(address(this), HOLDER, first));
        vm.expectRevert(
            abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, SPENDER, remaining, remaining + 1)
        );
        vm.prank(SPENDER);
        token.transferFrom(address(this), HOLDER, remaining + 1);
        assert(token.allowance(address(this), SPENDER) == remaining);
        assert(token.balanceOf(HOLDER) == first);

        vm.prank(SPENDER);
        assert(token.transferFrom(address(this), HOLDER, remaining));
        assert(token.balanceOf(HOLDER) == limit);
        assert(token.balanceOf(address(this)) == SUPPLY - limit);
        vm.prank(HOLDER);
        assert(token.transfer(address(this), limit));
        assert(token.balanceOf(address(this)) == SUPPLY);
        assert(token.balanceOf(HOLDER) == 0);
        assert(token.allowance(address(this), SPENDER) == 0);
        assert(token.totalSupply() == SUPPLY);
    }
}
