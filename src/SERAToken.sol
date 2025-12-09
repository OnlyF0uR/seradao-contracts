// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {ERC20Permit} from "@openzeppelin/contracts/token/ERC20/extensions/ERC20Permit.sol";
import {ERC20Votes} from "@openzeppelin/contracts/token/ERC20/extensions/ERC20Votes.sol";
import {Nonces} from "@openzeppelin/contracts/utils/Nonces.sol";

/// @title SERAToken
/// @notice Governance token for the Sera DAO
/// @dev Total supply: 1,000,000 SERA (18 decimals)
///
/// Token Distribution:
///   - Public Sale:     400,000 SERA (40%) - Immediate distribution
///   - Staking Rewards: 250,000 SERA (25%) - Linear emission over 5 years via StakingVault
///   - Treasury:        200,000 SERA (20%) - 4-year lock in Treasury contract
///   - Team:            150,000 SERA (15%) - 1-year cliff, then 4-year linear vesting
///
/// The deployer must call distribute() once after deploying all other contracts.
contract SERAToken is ERC20, ERC20Permit, ERC20Votes {
    uint256 public constant TOTAL_SUPPLY = 1_000_000 * 1e18;
    uint256 public constant PUBLIC_SALE_ALLOCATION = 400_000 * 1e18;
    uint256 public constant STAKING_ALLOCATION = 250_000 * 1e18;
    uint256 public constant TREASURY_ALLOCATION = 200_000 * 1e18;
    uint256 public constant TEAM_ALLOCATION = 150_000 * 1e18;

    address public immutable deployer;
    bool public distributed;

    event TokensDistributed(
        address indexed publicSale,
        address indexed stakingVault,
        address indexed treasury,
        address teamVesting
    );

    error AlreadyDistributed();
    error OnlyDeployer();
    error ZeroAddress();

    constructor() ERC20("Sera", "SERA") ERC20Permit("Sera") {
        deployer = msg.sender;
    }

    /// @notice Distribute tokens to all recipients. Can only be called once by deployer.
    /// @param publicSale Address to receive public sale tokens
    /// @param stakingVault Address of StakingVault contract
    /// @param treasury Address of Treasury contract  
    /// @param teamVesting Address of VestingWallet for team tokens
    function distribute(
        address publicSale,
        address stakingVault,
        address treasury,
        address teamVesting
    ) external {
        if (msg.sender != deployer) revert OnlyDeployer();
        if (distributed) revert AlreadyDistributed();
        if (publicSale == address(0)) revert ZeroAddress();
        if (stakingVault == address(0)) revert ZeroAddress();
        if (treasury == address(0)) revert ZeroAddress();
        if (teamVesting == address(0)) revert ZeroAddress();

        distributed = true;

        _mint(publicSale, PUBLIC_SALE_ALLOCATION);
        _mint(stakingVault, STAKING_ALLOCATION);
        _mint(treasury, TREASURY_ALLOCATION);
        _mint(teamVesting, TEAM_ALLOCATION);

        emit TokensDistributed(publicSale, stakingVault, treasury, teamVesting);
    }

    // ============ Required Overrides ============

    function _update(
        address from,
        address to,
        uint256 value
    ) internal override(ERC20, ERC20Votes) {
        super._update(from, to, value);
    }

    function nonces(
        address owner
    ) public view override(ERC20Permit, Nonces) returns (uint256) {
        return super.nonces(owner);
    }
}
