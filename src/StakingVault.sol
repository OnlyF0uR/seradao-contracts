// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

/// @title StakingVault
/// @notice Staking contract where users stake SERA tokens to earn rewards
/// @dev Rewards come from two sources:
///      1. Linear emission of staking rewards allocation (250k SERA over 5 years)
///      2. Buyback rewards deposited by the Treasury from arbitrage profits
contract StakingVault is ReentrancyGuard, Ownable {
    using SafeERC20 for IERC20;

    IERC20 public immutable seraToken;

    // Staking state
    uint256 public totalStaked;
    mapping(address => uint256) public stakedBalance;

    // Reward tracking (per-token accounting)
    uint256 public rewardPerTokenStored;
    mapping(address => uint256) public userRewardPerTokenPaid;
    mapping(address => uint256) public rewards;

    // Linear emission schedule for staking rewards (250k SERA over 5 years)
    uint256 public emissionStart;
    uint256 public emissionEnd;
    uint256 public emissionRate; // tokens per second
    uint256 public lastUpdateTime;

    // Treasury address that can deposit buyback rewards
    address public treasury;

    // Events
    event Staked(address indexed user, uint256 amount);
    event Withdrawn(address indexed user, uint256 amount);
    event RewardsClaimed(address indexed user, uint256 amount);
    event BuybackRewardsDeposited(uint256 amount);
    event TreasuryUpdated(address indexed newTreasury);
    event EmissionStarted(
        uint256 startTime,
        uint256 endTime,
        uint256 totalRewards
    );

    constructor(address _seraToken, address _owner) Ownable(_owner) {
        seraToken = IERC20(_seraToken);
    }

    // ============ Modifiers ============

    modifier updateReward(address account) {
        rewardPerTokenStored = rewardPerToken();
        lastUpdateTime = lastTimeRewardApplicable();

        if (account != address(0)) {
            rewards[account] = earned(account);
            userRewardPerTokenPaid[account] = rewardPerTokenStored;
        }
        _;
    }

    // ============ View Functions ============

    /// @notice Returns the last timestamp where rewards are applicable
    function lastTimeRewardApplicable() public view returns (uint256) {
        if (emissionStart == 0) return block.timestamp;
        return block.timestamp < emissionEnd ? block.timestamp : emissionEnd;
    }

    /// @notice Calculates the reward per token staked
    function rewardPerToken() public view returns (uint256) {
        if (totalStaked == 0) {
            return rewardPerTokenStored;
        }

        uint256 timeElapsed = lastTimeRewardApplicable() - lastUpdateTime;
        uint256 emissionRewards = timeElapsed * emissionRate;

        return rewardPerTokenStored + (emissionRewards * 1e18) / totalStaked;
    }

    /// @notice Calculates the earned rewards for an account
    function earned(address account) public view returns (uint256) {
        return
            (stakedBalance[account] *
                (rewardPerToken() - userRewardPerTokenPaid[account])) /
            1e18 +
            rewards[account];
    }

    // ============ User Functions ============

    /// @notice Stake SERA tokens
    /// @param amount Amount of SERA to stake
    function stake(
        uint256 amount
    ) external nonReentrant updateReward(msg.sender) {
        require(amount > 0, "Cannot stake 0");

        totalStaked += amount;
        stakedBalance[msg.sender] += amount;

        seraToken.safeTransferFrom(msg.sender, address(this), amount);

        emit Staked(msg.sender, amount);
    }

    /// @notice Withdraw staked SERA tokens
    /// @param amount Amount of SERA to withdraw
    function withdraw(
        uint256 amount
    ) external nonReentrant updateReward(msg.sender) {
        require(amount > 0, "Cannot withdraw 0");
        require(
            stakedBalance[msg.sender] >= amount,
            "Insufficient staked balance"
        );

        totalStaked -= amount;
        stakedBalance[msg.sender] -= amount;

        seraToken.safeTransfer(msg.sender, amount);

        emit Withdrawn(msg.sender, amount);
    }

    /// @notice Claim accumulated rewards
    function claimRewards() external nonReentrant updateReward(msg.sender) {
        uint256 reward = rewards[msg.sender];
        if (reward > 0) {
            rewards[msg.sender] = 0;
            seraToken.safeTransfer(msg.sender, reward);
            emit RewardsClaimed(msg.sender, reward);
        }
    }

    /// @notice Withdraw all staked tokens and claim rewards
    function exit() external nonReentrant updateReward(msg.sender) {
        uint256 stakedAmount = stakedBalance[msg.sender];
        if (stakedAmount > 0) {
            totalStaked -= stakedAmount;
            stakedBalance[msg.sender] = 0;
            seraToken.safeTransfer(msg.sender, stakedAmount);
            emit Withdrawn(msg.sender, stakedAmount);
        }

        uint256 reward = rewards[msg.sender];
        if (reward > 0) {
            rewards[msg.sender] = 0;
            seraToken.safeTransfer(msg.sender, reward);
            emit RewardsClaimed(msg.sender, reward);
        }
    }

    // ============ Treasury Functions ============

    /// @notice Deposit buyback rewards from arbitrage profits
    /// @dev Only callable by the treasury contract
    /// @param amount Amount of SERA tokens to distribute as rewards
    function depositBuybackRewards(
        uint256 amount
    ) external updateReward(address(0)) {
        require(msg.sender == treasury, "Only treasury");
        require(amount > 0, "Cannot deposit 0");

        // Transfer tokens from treasury
        seraToken.safeTransferFrom(msg.sender, address(this), amount);

        // Add to reward pool by increasing rewardPerTokenStored
        if (totalStaked > 0) {
            rewardPerTokenStored += (amount * 1e18) / totalStaked;
        }

        emit BuybackRewardsDeposited(amount);
    }

    // ============ Admin Functions ============

    /// @notice Set the treasury address
    /// @param _treasury New treasury address
    function setTreasury(address _treasury) external onlyOwner {
        require(_treasury != address(0), "Invalid treasury address");
        treasury = _treasury;
        emit TreasuryUpdated(_treasury);
    }

    /// @notice Start the linear emission schedule by transferring tokens from caller
    /// @param totalRewards Total SERA tokens to emit over the duration
    /// @param duration Duration in seconds for the emission
    function startEmission(
        uint256 totalRewards,
        uint256 duration
    ) external onlyOwner updateReward(address(0)) {
        require(emissionStart == 0, "Emission already started");
        require(totalRewards > 0, "No rewards to emit");
        require(duration > 0, "Duration must be > 0");

        // Transfer staking rewards to this contract
        seraToken.safeTransferFrom(msg.sender, address(this), totalRewards);

        _startEmission(totalRewards, duration);
    }

    /// @notice Start the linear emission schedule using tokens already in contract
    /// @dev Use this when tokens were minted directly to the vault (e.g., during deployment)
    /// @param totalRewards Total SERA tokens to emit over the duration (must be <= balance)
    /// @param duration Duration in seconds for the emission
    function startEmissionFromBalance(
        uint256 totalRewards,
        uint256 duration
    ) external onlyOwner updateReward(address(0)) {
        require(emissionStart == 0, "Emission already started");
        require(totalRewards > 0, "No rewards to emit");
        require(duration > 0, "Duration must be > 0");

        // Verify we have enough tokens (excluding any staked tokens)
        uint256 available = seraToken.balanceOf(address(this)) - totalStaked;
        require(available >= totalRewards, "Insufficient balance for emission");

        _startEmission(totalRewards, duration);
    }

    /// @notice Internal function to start emission
    function _startEmission(uint256 totalRewards, uint256 duration) internal {
        emissionStart = block.timestamp;
        emissionEnd = block.timestamp + duration;
        emissionRate = totalRewards / duration;
        lastUpdateTime = block.timestamp;

        emit EmissionStarted(emissionStart, emissionEnd, totalRewards);
    }
}
