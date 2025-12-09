// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {SERAToken} from "../src/SERAToken.sol";
import {StakingVault} from "../src/StakingVault.sol";

contract StakingVaultTest is Test {
    SERAToken public token;
    StakingVault public vault;

    address public owner = address(this);
    address public publicSale = address(0x1);
    address public alice = address(0x2);
    address public bob = address(0x3);
    address public treasury = address(0x4);
    address public teamVesting = address(0x5);

    uint256 public constant STAKING_REWARDS = 250_000 * 1e18;

    function setUp() public {
        // Simple sequential deployment - no address prediction needed
        token = new SERAToken();
        vault = new StakingVault(address(token), owner);

        // Distribute tokens (vault receives STAKING_ALLOCATION)
        token.distribute(publicSale, address(vault), treasury, teamVesting);

        // Set treasury on vault
        vault.setTreasury(treasury);
    }

    function test_VaultReceivedTokens() public view {
        assertEq(token.balanceOf(address(vault)), STAKING_REWARDS);
    }

    function test_Stake() public {
        // Fund alice from public sale
        vm.prank(publicSale);
        token.transfer(alice, 10_000 * 1e18);

        uint256 stakeAmount = 1000 * 1e18;

        vm.startPrank(alice);
        token.approve(address(vault), stakeAmount);
        vault.stake(stakeAmount);
        vm.stopPrank();

        assertEq(vault.stakedBalance(alice), stakeAmount);
        assertEq(vault.totalStaked(), stakeAmount);
    }

    function test_Withdraw() public {
        vm.prank(publicSale);
        token.transfer(alice, 10_000 * 1e18);

        uint256 stakeAmount = 1000 * 1e18;

        vm.startPrank(alice);
        token.approve(address(vault), stakeAmount);
        vault.stake(stakeAmount);
        vault.withdraw(500 * 1e18);
        vm.stopPrank();

        assertEq(vault.stakedBalance(alice), 500 * 1e18);
        assertEq(token.balanceOf(alice), 9500 * 1e18);
    }

    function test_StartEmissionFromBalance() public {
        uint256 duration = 5 * 365 days;

        // Vault already has STAKING_REWARDS from distribution
        vault.startEmissionFromBalance(STAKING_REWARDS, duration);

        assertEq(vault.emissionRate(), STAKING_REWARDS / duration);
        assertEq(vault.emissionStart(), block.timestamp);
        assertEq(vault.emissionEnd(), block.timestamp + duration);
    }

    function test_StartEmissionTransfer() public {
        // Deploy fresh vault without pre-funded tokens
        StakingVault freshVault = new StakingVault(address(token), owner);

        uint256 duration = 5 * 365 days;
        uint256 rewards = 100_000 * 1e18;

        // Get tokens from public sale
        vm.prank(publicSale);
        token.transfer(owner, rewards);

        token.approve(address(freshVault), rewards);
        freshVault.startEmission(rewards, duration);

        assertEq(freshVault.emissionRate(), rewards / duration);
    }

    function test_EarnRewardsFromEmission() public {
        // Start emission
        uint256 duration = 5 * 365 days;
        vault.startEmissionFromBalance(STAKING_REWARDS, duration);

        // Fund and stake as alice
        vm.prank(publicSale);
        token.transfer(alice, 10_000 * 1e18);

        uint256 stakeAmount = 1000 * 1e18;
        vm.startPrank(alice);
        token.approve(address(vault), stakeAmount);
        vault.stake(stakeAmount);
        vm.stopPrank();

        // Fast forward 1 year
        vm.warp(block.timestamp + 365 days);

        // Check earned rewards (should be ~1/5 of total since 1 year passed)
        uint256 earned = vault.earned(alice);
        uint256 expectedRewards = STAKING_REWARDS / 5;

        // Allow 0.1% tolerance for rounding
        assertApproxEqRel(earned, expectedRewards, 0.001e18);
    }

    function test_BuybackRewardsDistribution() public {
        // Fund alice
        vm.prank(publicSale);
        token.transfer(alice, 10_000 * 1e18);

        // Alice stakes
        uint256 stakeAmount = 1000 * 1e18;
        vm.startPrank(alice);
        token.approve(address(vault), stakeAmount);
        vault.stake(stakeAmount);
        vm.stopPrank();

        // Simulate treasury depositing buyback rewards
        uint256 buybackReward = 100 * 1e18;
        vm.prank(treasury);
        token.transfer(address(this), buybackReward);

        // Set test contract as treasury for deposit
        vault.setTreasury(address(this));
        token.approve(address(vault), buybackReward);
        vault.depositBuybackRewards(buybackReward);

        // Alice should have earned the full buyback reward
        assertEq(vault.earned(alice), buybackReward);
    }

    function test_MultipleStakersShareRewards() public {
        // Fund alice and bob
        vm.prank(publicSale);
        token.transfer(alice, 10_000 * 1e18);
        vm.prank(publicSale);
        token.transfer(bob, 10_000 * 1e18);

        // Both stake equal amounts
        uint256 stakeAmount = 1000 * 1e18;

        vm.startPrank(alice);
        token.approve(address(vault), stakeAmount);
        vault.stake(stakeAmount);
        vm.stopPrank();

        vm.startPrank(bob);
        token.approve(address(vault), stakeAmount);
        vault.stake(stakeAmount);
        vm.stopPrank();

        // Deposit buyback rewards
        uint256 buybackReward = 100 * 1e18;
        vm.prank(treasury);
        token.transfer(address(this), buybackReward);

        vault.setTreasury(address(this));
        token.approve(address(vault), buybackReward);
        vault.depositBuybackRewards(buybackReward);

        // Both should earn half the reward
        assertEq(vault.earned(alice), buybackReward / 2);
        assertEq(vault.earned(bob), buybackReward / 2);
    }

    function test_ClaimRewards() public {
        vm.prank(publicSale);
        token.transfer(alice, 10_000 * 1e18);

        // Alice stakes
        uint256 stakeAmount = 1000 * 1e18;
        vm.startPrank(alice);
        token.approve(address(vault), stakeAmount);
        vault.stake(stakeAmount);
        vm.stopPrank();

        // Deposit buyback rewards
        uint256 buybackReward = 100 * 1e18;
        vm.prank(treasury);
        token.transfer(address(this), buybackReward);

        vault.setTreasury(address(this));
        token.approve(address(vault), buybackReward);
        vault.depositBuybackRewards(buybackReward);

        // Alice claims rewards
        uint256 balanceBefore = token.balanceOf(alice);

        vm.prank(alice);
        vault.claimRewards();

        assertEq(token.balanceOf(alice), balanceBefore + buybackReward);
        assertEq(vault.earned(alice), 0);
    }

    function test_Exit() public {
        vm.prank(publicSale);
        token.transfer(alice, 10_000 * 1e18);

        // Alice stakes
        uint256 stakeAmount = 1000 * 1e18;
        vm.startPrank(alice);
        token.approve(address(vault), stakeAmount);
        vault.stake(stakeAmount);
        vm.stopPrank();

        // Deposit buyback rewards
        uint256 buybackReward = 100 * 1e18;
        vm.prank(treasury);
        token.transfer(address(this), buybackReward);

        vault.setTreasury(address(this));
        token.approve(address(vault), buybackReward);
        vault.depositBuybackRewards(buybackReward);

        // Alice exits (withdraw all + claim)
        uint256 balanceBefore = token.balanceOf(alice);

        vm.prank(alice);
        vault.exit();

        // Should have original stake + rewards
        assertEq(token.balanceOf(alice), balanceBefore + stakeAmount + buybackReward);
        assertEq(vault.stakedBalance(alice), 0);
    }

    function test_OnlyTreasuryCanDepositBuybackRewards() public {
        vm.prank(alice);
        vm.expectRevert("Only treasury");
        vault.depositBuybackRewards(100 * 1e18);
    }

    function test_StartEmissionFromBalanceInsufficientBalance() public {
        uint256 duration = 5 * 365 days;
        uint256 tooMuch = STAKING_REWARDS + 1;

        vm.expectRevert("Insufficient balance for emission");
        vault.startEmissionFromBalance(tooMuch, duration);
    }

    function test_CannotStartEmissionTwice() public {
        uint256 duration = 5 * 365 days;

        vault.startEmissionFromBalance(STAKING_REWARDS, duration);

        vm.expectRevert("Emission already started");
        vault.startEmissionFromBalance(1, duration);
    }
}
