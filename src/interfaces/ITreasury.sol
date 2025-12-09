// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

/// @title ITreasury
/// @notice Interface for the Treasury contract
interface ITreasury {
    // ============ Events ============

    event AgentTokenLimitSet(address indexed agent, address indexed token, uint256 limit);
    event AgentFunded(address indexed agent, address indexed token, uint256 amount);
    event AgentReturned(address indexed agent, address indexed token, uint256 amount);
    event BuybackExecuted(address indexed tokenIn, uint256 amountIn, uint24 poolFee, uint256 seraReceived);
    event RewardsDistributed(uint256 amount);
    event StakingVaultUpdated(address indexed newVault);
    event SwapRouterUpdated(address indexed newRouter);
    event SeraWithdrawn(address indexed to, uint256 amount);

    // ============ Agent Management ============

    /// @notice Set an agent's limit for a specific token
    /// @dev Setting limit > 0 implicitly "registers" the agent for that token
    ///      Setting limit = 0 removes access for that token
    /// @param agent The agent address
    /// @param token The token address (use NATIVE for native token)
    /// @param limit The funding limit (0 to remove access)
    function setAgentTokenLimit(address agent, address token, uint256 limit) external;

    /// @notice Batch set an agent's limits for multiple tokens
    /// @param agent The agent address
    /// @param tokens Array of token addresses (use NATIVE for native token)
    /// @param limits Array of corresponding limits
    function setAgentTokenLimits(address agent, address[] calldata tokens, uint256[] calldata limits) external;

    /// @notice Send native token (as wrapped) to an agent
    /// @param agent The agent to fund
    /// @param amount Amount of native token to convert and send
    function fundAgentNative(address agent, uint256 amount) external;

    /// @notice Send ERC20 tokens to an agent
    /// @param agent The agent to fund
    /// @param token The token to send
    /// @param amount Amount of tokens to send
    function fundAgent(address agent, address token, uint256 amount) external;

    /// @notice Return tokens to treasury and reduce outstanding funded amount
    /// @param token The token to return
    /// @param amount Amount to return
    function returnFunds(address token, uint256 amount) external;

    /// @notice Return native token to treasury and reduce outstanding funded amount
    function returnNative() external payable;

    // ============ Buyback Functions ============

    /// @notice Execute a buyback using native token (wraps first)
    /// @param amount Amount of native token to use for buyback
    /// @param poolFee Uniswap V3 pool fee tier (100, 500, 3000, or 10000)
    /// @param minSeraOut Minimum SERA tokens expected (slippage protection)
    function executeBuyback(uint256 amount, uint24 poolFee, uint256 minSeraOut) external;

    /// @notice Execute a buyback using any ERC20 token
    /// @param token The token to swap for SERA
    /// @param amount Amount of token to use for buyback
    /// @param poolFee Uniswap V3 pool fee tier (100, 500, 3000, or 10000)
    /// @param minSeraOut Minimum SERA tokens expected (slippage protection)
    function executeBuybackWithToken(address token, uint256 amount, uint24 poolFee, uint256 minSeraOut) external;

    // ============ SERA Withdrawal ============

    /// @notice Withdraw SERA tokens after the 4-year lock period
    /// @param to Recipient address
    /// @param amount Amount to withdraw
    function withdrawSera(address to, uint256 amount) external;

    // ============ Admin Functions ============

    /// @notice Set the staking vault address
    function setStakingVault(address _stakingVault) external;

    /// @notice Update the swap router address
    function setSwapRouter(address _swapRouter) external;

    // ============ View Functions ============

    /// @notice Sentinel address representing native token (ETH, MATIC, AVAX, etc.)
    function NATIVE() external pure returns (address);

    /// @notice Check if SERA tokens are unlocked
    function isSeraUnlocked() external view returns (bool);

    /// @notice Get the remaining lock time for SERA tokens
    function seraLockTimeRemaining() external view returns (uint256);

    /// @notice Get an agent's limit for a specific token
    function getAgentTokenLimit(address agent, address token) external view returns (uint256);

    /// @notice Get an agent's funded amount for a specific token
    function getAgentTokenFunded(address agent, address token) external view returns (uint256);

    /// @notice Get an agent's available capacity for a specific token
    function getAgentAvailableCapacity(address agent, address token) external view returns (uint256);
}
