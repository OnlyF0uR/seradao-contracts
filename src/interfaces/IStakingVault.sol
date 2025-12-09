// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

/// @title IStakingVault
/// @notice Interface for the StakingVault contract
interface IStakingVault {
    // ============ Events ============

    event Staked(address indexed user, uint256 amount);
    event Withdrawn(address indexed user, uint256 amount);
    event RewardsClaimed(address indexed user, uint256 amount);
    event BuybackRewardsDeposited(uint256 amount);
    event TreasuryUpdated(address indexed newTreasury);
    event EmissionStarted(uint256 startTime, uint256 endTime, uint256 totalRewards);

    // ============ View Functions ============

    /// @notice Returns the last timestamp where rewards are applicable
    function lastTimeRewardApplicable() external view returns (uint256);

    /// @notice Calculates the reward per token staked
    function rewardPerToken() external view returns (uint256);

    /// @notice Calculates the earned rewards for an account
    function earned(address account) external view returns (uint256);

    /// @notice Total amount of SERA staked
    function totalStaked() external view returns (uint256);

    /// @notice Staked balance for a user
    function stakedBalance(address account) external view returns (uint256);

    /// @notice Treasury address
    function treasury() external view returns (address);

    // ============ User Functions ============

    /// @notice Stake SERA tokens
    /// @param amount Amount of SERA to stake
    function stake(uint256 amount) external;

    /// @notice Withdraw staked SERA tokens
    /// @param amount Amount of SERA to withdraw
    function withdraw(uint256 amount) external;

    /// @notice Claim accumulated rewards
    function claimRewards() external;

    /// @notice Withdraw all staked tokens and claim rewards
    function exit() external;

    // ============ Treasury Functions ============

    /// @notice Deposit buyback rewards from arbitrage profits
    /// @dev Only callable by the treasury contract
    /// @param amount Amount of SERA tokens to distribute as rewards
    function depositBuybackRewards(uint256 amount) external;

    // ============ Admin Functions ============

    /// @notice Set the treasury address
    /// @param _treasury New treasury address
    function setTreasury(address _treasury) external;

    /// @notice Start the linear emission schedule by transferring tokens from caller
    /// @param totalRewards Total SERA tokens to emit over the duration
    /// @param duration Duration in seconds for the emission
    function startEmission(uint256 totalRewards, uint256 duration) external;

    /// @notice Start the linear emission schedule using tokens already in contract
    /// @param totalRewards Total SERA tokens to emit over the duration
    /// @param duration Duration in seconds for the emission
    function startEmissionFromBalance(uint256 totalRewards, uint256 duration) external;
}
