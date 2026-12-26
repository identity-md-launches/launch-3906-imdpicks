// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IMDPicks} from "../src/IMDPicks.sol";
import {IERC20} from "../lib/openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";
import {IERC20Errors} from "../lib/openzeppelin-contracts/contracts/interfaces/draft-IERC6093.sol";

interface Vm {
    function prank(address sender) external;
    function expectRevert(bytes calldata reason) external;
    function expectEmit(bool topic1, bool topic2, bool topic3, bool data, uint64 count) external;
}

contract IMDPicksTest {
    Vm private constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));
    uint256 private constant SUPPLY = 1e27;
    address private constant HOLDER = address(0xA11CE);
    address private constant SPENDER = address(0xB0B);
    address private constant DISTRIBUTOR = address(0xD157);
    address private constant POOL_MANAGER = address(0x9001);

    IMDPicks private token;

    function setUp() public {
        token = new IMDPicks();
    }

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
}
