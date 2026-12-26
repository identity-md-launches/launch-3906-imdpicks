# IMDPicks (PICKS)

[IMDPicks](src/IMDPicks.sol) is a fixed-supply ERC-20 for Ethereum mainnet (chain ID 1).
Its constructor mints the full supply once to the immediate deployer (`msg.sender`).
For this launch, the deployer is the IdentityMD factory.

| Deployment field | Value |
| --- | --- |
| Solidity contract | `IMDPicks` |
| Constructor arguments | None |
| Name and symbol | `IMDPicks` and `PICKS` |
| Decimals | 18 |
| Whole supply (`WHOLE_TOKENS`) | 1,000,000,000 PICKS |
| Total supply in base units | `1000000000000000000000000000` |

## Launch responsibilities

The launch operator supplies the manifest and deploys through the factory. There are no
application contracts, linked libraries, initializer calls or token configuration steps.
The factory handles distribution after construction.

| Destination | Allocation |
| --- | --- |
| Swarm Merkle distributor | 10% (100,000,000 PICKS) |
| Single-sided PICKS/IMD pool | 80% budget (800,000,000 PICKS) |
| Requester at `0xbb85c1b7540d9e7b56f7a595fc1ff7dd07cb0823` | Remainder (10% target) |

The launch pairs PICKS with IMD (`0xd34a99bc0f67ae1bbd63c660e6d0b0dd03e263b7`).
The pool fee is `12500` (1.25%) and tick spacing is `60`. The deployer derives
the opening price from the 2,500 IMD initial market cap, supply and currency order.
The token charges no transfer fee and has no special cases for launch addresses.

## After launch

The operator should verify the deployed bytecode, the single mint event to the factory,
the total supply and the distribution transfers. The token has no owner, upgrades,
pause, freeze, recovery, burn or additional mint functions. No ongoing administration is required.

Holders manage their own transfers and allowances. Use the intended amount for approvals.
An allowance of `type(uint256).max` persists across spends until the holder changes it.
Calling `approve(spender, 0)` revokes the allowance. Transfers to the zero address revert.

## Local checks

Foundry uses Solidity 0.8.26, the Cancun EVM, 200 optimizer runs and `bytecode_hash = "none"`.
The required [OpenZeppelin Contracts 5.4.0](lib/openzeppelin-contracts/contracts/token/ERC20/ERC20.sol)
sources and [MIT license](lib/openzeppelin-contracts/LICENSE) are included as ordinary files.
With Foundry and the pinned compiler installed, the project builds and tests offline.

```sh
forge build
FOUNDRY_FUZZ_SEED=0xa6b94ffd2d4ba4610400fe23f45de2f6aeba31f91e96da3558af148ed9524429 forge test
forge fmt --check
```

The [tests](test/IMDPicks.t.sol) check the mint, metadata, balance conservation, approvals,
reverts and exact transfers between simulated launch participants. Full pool initialization
and swaps belong to the separate launch verifier. Independent review remains a pre-release step.
