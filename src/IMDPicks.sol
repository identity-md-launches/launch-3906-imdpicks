// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {ERC20} from "../lib/openzeppelin-contracts/contracts/token/ERC20/ERC20.sol";

/// @notice Fixed-supply ERC-20. The deploying factory receives all PICKS for distribution.
contract IMDPicks is ERC20 {
    uint256 private constant WHOLE_TOKENS = 1_000_000_000;

    constructor() ERC20("IMDPicks", "PICKS") {
        _mint(msg.sender, WHOLE_TOKENS * 10 ** decimals());
    }
}
