// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

/// @title IWrappedNative
/// @notice Interface for wrapped native tokens (WETH, WMATIC, WAVAX, etc.)
/// @dev Extends IERC20 with deposit and withdraw functionality
interface IWrappedNative is IERC20 {
    /// @notice Deposit native token and receive wrapped token
    function deposit() external payable;

    /// @notice Withdraw native token by burning wrapped token
    /// @param amount Amount to withdraw
    function withdraw(uint256 amount) external;
}
