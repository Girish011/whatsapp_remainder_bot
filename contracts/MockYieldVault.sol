// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {ERC4626} from "@openzeppelin/contracts/token/ERC20/extensions/ERC4626.sol";

import {MockERC20} from "./MockERC20.sol";

/// @dev Minimal ERC4626 vault. "Yield" is simulated by minting underlying into the vault.
contract MockYieldVault is ERC4626 {
    constructor(IERC20 asset_) ERC20("Mock Yield Vault Share", "mYVS") ERC4626(asset_) {}

    function simulateYield(uint256 assets) external {
        // In real vaults, yield arrives via interest, rewards, etc.
        MockERC20(address(asset())).mint(address(this), assets);
    }
}
