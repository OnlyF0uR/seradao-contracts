// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

import {IStakingVault} from "./interfaces/IStakingVault.sol";
import {ISwapRouter} from "./interfaces/ISwapRouter.sol";
import {IWrappedNative} from "./interfaces/IWrappedNative.sol";

/// @title Treasury
/// @notice Manages DAO funds, agent operations, and executes buybacks from arbitrage profits
/// @dev SERA tokens are locked for 4 years. Operational funds can be sent to agents with token limits.
///      An agent is implicitly "registered" when they have a limit > 0 for any token.
///      Profits flow back and are used for buybacks distributed to stakers.
contract Treasury is Ownable, ReentrancyGuard {
    using SafeERC20 for IERC20;

    // ============ Constants ============

    /// @notice Sentinel address representing native token (ETH, MATIC, AVAX, etc.)
    address public constant NATIVE = address(0xEeeeeEeeeEeEeeEeEeEeeEEEeeeeEeeeeeeeEEeE);

    // ============ Immutables ============

    IERC20 public immutable seraToken;
    IWrappedNative public immutable wrappedNative;

    // SERA token lock (4 years for trusted DAO)
    uint256 public immutable seraUnlockTime;
    uint256 public constant SERA_LOCK_DURATION = 4 * 365 days;

    // ============ State Variables ============

    ISwapRouter public swapRouter;
    IStakingVault public stakingVault;

    // Agent funding limits per token: agent => token => limit
    // An agent with limit > 0 for a token can be funded that token
    // Use NATIVE constant for native token limits
    mapping(address => mapping(address => uint256)) public agentTokenLimit;

    // Agent funded amounts per token: agent => token => funded amount
    mapping(address => mapping(address => uint256)) public agentTokenFunded;

    // ============ Events ============

    event AgentTokenLimitSet(address indexed agent, address indexed token, uint256 limit);
    event AgentFunded(address indexed agent, address indexed token, uint256 amount);
    event AgentReturned(address indexed agent, address indexed token, uint256 amount);
    event BuybackExecuted(address indexed tokenIn, uint256 amountIn, uint24 poolFee, uint256 seraReceived);
    event RewardsDistributed(uint256 amount);
    event StakingVaultUpdated(address indexed newVault);
    event SwapRouterUpdated(address indexed newRouter);
    event SeraWithdrawn(address indexed to, uint256 amount);

    // ============ Constructor ============

    constructor(
        address _seraToken,
        address _swapRouter,
        address _wrappedNative,
        address _owner
    ) Ownable(_owner) {
        require(_seraToken != address(0), "Invalid SERA token");
        require(_swapRouter != address(0), "Invalid swap router");
        require(_wrappedNative != address(0), "Invalid wrapped native");

        seraToken = IERC20(_seraToken);
        swapRouter = ISwapRouter(_swapRouter);
        wrappedNative = IWrappedNative(_wrappedNative);
        seraUnlockTime = block.timestamp + SERA_LOCK_DURATION;
    }

    // ============ Receive ============

    /// @notice Accept native token from anyone (agents returning profits, direct transfers, etc.)
    receive() external payable {}

    // ============ Agent Management ============

    /// @notice Set an agent's limit for a specific token
    /// @dev Setting limit > 0 implicitly "registers" the agent for that token
    ///      Setting limit = 0 removes access for that token
    /// @param agent The agent address
    /// @param token The token address (use NATIVE for native token)
    /// @param limit The funding limit (0 to remove access)
    function setAgentTokenLimit(
        address agent,
        address token,
        uint256 limit
    ) external onlyOwner {
        require(agent != address(0), "Invalid agent address");
        require(token != address(seraToken), "Cannot set limit for SERA");

        agentTokenLimit[agent][token] = limit;
        emit AgentTokenLimitSet(agent, token, limit);
    }

    /// @notice Batch set an agent's limits for multiple tokens
    /// @param agent The agent address
    /// @param tokens Array of token addresses (use NATIVE for native token)
    /// @param limits Array of corresponding limits
    function setAgentTokenLimits(
        address agent,
        address[] calldata tokens,
        uint256[] calldata limits
    ) external onlyOwner {
        require(agent != address(0), "Invalid agent address");
        require(tokens.length == limits.length, "Arrays length mismatch");

        for (uint256 i = 0; i < tokens.length; i++) {
            require(tokens[i] != address(seraToken), "Cannot set limit for SERA");
            agentTokenLimit[agent][tokens[i]] = limits[i];
            emit AgentTokenLimitSet(agent, tokens[i], limits[i]);
        }
    }

    /// @notice Send native token (as wrapped) to an agent
    /// @dev Converts native to wrapped native before sending. Agent must have NATIVE limit > 0.
    /// @param agent The agent to fund
    /// @param amount Amount of native token to convert and send
    function fundAgentNative(address agent, uint256 amount) external onlyOwner nonReentrant {
        require(amount > 0, "Amount must be > 0");

        uint256 limit = agentTokenLimit[agent][NATIVE];
        uint256 funded = agentTokenFunded[agent][NATIVE];
        require(limit > 0, "Agent has no native token limit");
        require(funded + amount <= limit, "Exceeds agent limit");
        require(address(this).balance >= amount, "Insufficient native balance");

        agentTokenFunded[agent][NATIVE] = funded + amount;

        wrappedNative.deposit{value: amount}();
        IERC20(address(wrappedNative)).safeTransfer(agent, amount);

        emit AgentFunded(agent, NATIVE, amount);
    }

    /// @notice Send ERC20 tokens to an agent
    /// @dev Agent must have a limit > 0 for the token. Cannot send SERA.
    /// @param agent The agent to fund
    /// @param token The token to send
    /// @param amount Amount of tokens to send
    function fundAgent(
        address agent,
        address token,
        uint256 amount
    ) external onlyOwner nonReentrant {
        require(token != address(0), "Use fundAgentNative for native");
        require(token != address(seraToken), "SERA is locked");
        require(amount > 0, "Amount must be > 0");

        uint256 limit = agentTokenLimit[agent][token];
        uint256 funded = agentTokenFunded[agent][token];
        require(limit > 0, "Agent has no limit for this token");
        require(funded + amount <= limit, "Exceeds agent limit");

        agentTokenFunded[agent][token] = funded + amount;

        IERC20(token).safeTransfer(agent, amount);

        emit AgentFunded(agent, token, amount);
    }

    /// @notice Return tokens to treasury and reduce outstanding funded amount
    /// @dev Caller must have been funded this token (agentTokenFunded > 0).
    ///      Approve this contract to spend the tokens first.
    /// @param token The token to return
    /// @param amount Amount to return
    function returnFunds(address token, uint256 amount) external nonReentrant {
        require(token != address(0), "Use returnNative for native");
        require(amount > 0, "Amount must be > 0");

        uint256 funded = agentTokenFunded[msg.sender][token];
        require(funded > 0, "No outstanding funds for this token");

        // Reduce funded amount (cap at 0 to handle returning profits)
        if (amount >= funded) {
            agentTokenFunded[msg.sender][token] = 0;
        } else {
            agentTokenFunded[msg.sender][token] = funded - amount;
        }

        IERC20(token).safeTransferFrom(msg.sender, address(this), amount);

        emit AgentReturned(msg.sender, token, amount);
    }

    /// @notice Return native token to treasury and reduce outstanding funded amount
    /// @dev Caller must have been funded native token (agentTokenFunded[NATIVE] > 0)
    function returnNative() external payable nonReentrant {
        require(msg.value > 0, "Amount must be > 0");

        uint256 funded = agentTokenFunded[msg.sender][NATIVE];
        require(funded > 0, "No outstanding native funds");

        // Reduce funded amount (cap at 0 to handle returning profits)
        if (msg.value >= funded) {
            agentTokenFunded[msg.sender][NATIVE] = 0;
        } else {
            agentTokenFunded[msg.sender][NATIVE] = funded - msg.value;
        }

        emit AgentReturned(msg.sender, NATIVE, msg.value);
    }

    // ============ Buyback Functions ============

    /// @notice Execute a buyback using native token (wraps first)
    /// @param amount Amount of native token to use for buyback
    /// @param poolFee Uniswap V3 pool fee tier (100, 500, 3000, or 10000)
    /// @param minSeraOut Minimum SERA tokens expected (slippage protection)
    function executeBuyback(
        uint256 amount,
        uint24 poolFee,
        uint256 minSeraOut
    ) external nonReentrant onlyOwner {
        require(address(stakingVault) != address(0), "Staking vault not set");
        require(amount > 0, "Amount must be > 0");
        require(address(this).balance >= amount, "Insufficient native balance");

        wrappedNative.deposit{value: amount}();

        uint256 seraReceived = _executeSwap(address(wrappedNative), amount, poolFee, minSeraOut);

        emit BuybackExecuted(NATIVE, amount, poolFee, seraReceived);

        _distributeToStakers(seraReceived);
    }

    /// @notice Execute a buyback using any ERC20 token
    /// @param token The token to swap for SERA
    /// @param amount Amount of token to use for buyback
    /// @param poolFee Uniswap V3 pool fee tier (100, 500, 3000, or 10000)
    /// @param minSeraOut Minimum SERA tokens expected (slippage protection)
    function executeBuybackWithToken(
        address token,
        uint256 amount,
        uint24 poolFee,
        uint256 minSeraOut
    ) external nonReentrant onlyOwner {
        require(address(stakingVault) != address(0), "Staking vault not set");
        require(token != address(0), "Use executeBuyback for native");
        require(token != address(seraToken), "Cannot buyback with SERA");
        require(amount > 0, "Amount must be > 0");

        uint256 balance = IERC20(token).balanceOf(address(this));
        require(balance >= amount, "Insufficient token balance");

        uint256 seraReceived = _executeSwap(token, amount, poolFee, minSeraOut);

        emit BuybackExecuted(token, amount, poolFee, seraReceived);

        _distributeToStakers(seraReceived);
    }

    /// @notice Internal function to execute swap on Uniswap V3
    function _executeSwap(
        address tokenIn,
        uint256 amountIn,
        uint24 poolFee,
        uint256 minAmountOut
    ) internal returns (uint256 amountOut) {
        require(
            poolFee == 100 || poolFee == 500 || poolFee == 3000 || poolFee == 10000,
            "Invalid fee tier"
        );

        IERC20(tokenIn).safeIncreaseAllowance(address(swapRouter), amountIn);

        ISwapRouter.ExactInputSingleParams memory params = ISwapRouter.ExactInputSingleParams({
            tokenIn: tokenIn,
            tokenOut: address(seraToken),
            fee: poolFee,
            recipient: address(this),
            deadline: block.timestamp,
            amountIn: amountIn,
            amountOutMinimum: minAmountOut,
            sqrtPriceLimitX96: 0
        });

        amountOut = swapRouter.exactInputSingle(params);
    }

    /// @notice Distribute SERA rewards to stakers via the staking vault
    function _distributeToStakers(uint256 amount) internal {
        if (amount > 0) {
            seraToken.safeIncreaseAllowance(address(stakingVault), amount);
            stakingVault.depositBuybackRewards(amount);
            emit RewardsDistributed(amount);
        }
    }

    // ============ SERA Withdrawal (Time-locked) ============

    /// @notice Withdraw SERA tokens after the 4-year lock period
    /// @param to Recipient address
    /// @param amount Amount to withdraw
    function withdrawSera(address to, uint256 amount) external onlyOwner {
        require(block.timestamp >= seraUnlockTime, "SERA still locked");
        require(to != address(0), "Invalid recipient");
        require(amount > 0, "Amount must be > 0");

        seraToken.safeTransfer(to, amount);
        emit SeraWithdrawn(to, amount);
    }

    // ============ Admin Functions ============

    /// @notice Set the staking vault address
    function setStakingVault(address _stakingVault) external onlyOwner {
        require(_stakingVault != address(0), "Invalid address");
        stakingVault = IStakingVault(_stakingVault);
        emit StakingVaultUpdated(_stakingVault);
    }

    /// @notice Update the swap router address
    function setSwapRouter(address _swapRouter) external onlyOwner {
        require(_swapRouter != address(0), "Invalid address");
        swapRouter = ISwapRouter(_swapRouter);
        emit SwapRouterUpdated(_swapRouter);
    }

    // ============ View Functions ============

    /// @notice Check if SERA tokens are unlocked
    function isSeraUnlocked() external view returns (bool) {
        return block.timestamp >= seraUnlockTime;
    }

    /// @notice Get the remaining lock time for SERA tokens
    function seraLockTimeRemaining() external view returns (uint256) {
        if (block.timestamp >= seraUnlockTime) {
            return 0;
        }
        return seraUnlockTime - block.timestamp;
    }

    /// @notice Get an agent's limit for a specific token
    function getAgentTokenLimit(address agent, address token) external view returns (uint256) {
        return agentTokenLimit[agent][token];
    }

    /// @notice Get an agent's funded amount for a specific token
    function getAgentTokenFunded(address agent, address token) external view returns (uint256) {
        return agentTokenFunded[agent][token];
    }

    /// @notice Get an agent's available capacity for a specific token
    function getAgentAvailableCapacity(address agent, address token) external view returns (uint256) {
        uint256 limit = agentTokenLimit[agent][token];
        uint256 funded = agentTokenFunded[agent][token];
        if (funded >= limit) {
            return 0;
        }
        return limit - funded;
    }
}
