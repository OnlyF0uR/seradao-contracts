// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

import {Script, console} from "forge-std/Script.sol";
import {VestingWallet} from "@openzeppelin/contracts/finance/VestingWallet.sol";
import {SERAToken} from "../src/SERAToken.sol";
import {StakingVault} from "../src/StakingVault.sol";
import {Treasury} from "../src/Treasury.sol";

/// @title DeploySera
/// @notice Deployment script for the complete Sera DAO system
/// @dev Simple sequential deployment - no nonce prediction needed:
///      1. Deploy SERAToken (no minting yet)
///      2. Deploy StakingVault (needs token address)
///      3. Deploy Treasury (needs token address)
///      4. Deploy VestingWallet for team
///      5. Call token.distribute() to mint to all recipients
///      6. Configure cross-references
///      7. Start staking emission
contract DeploySera is Script {
    uint64 public constant TEAM_CLIFF = 365 days;
    uint64 public constant TEAM_VESTING_DURATION = 4 * 365 days;
    uint256 public constant STAKING_DURATION = 5 * 365 days;

    function run() external {
        // Load configuration
        address owner = vm.envAddress("OWNER_ADDRESS");
        address publicSale = vm.envAddress("PUBLIC_SALE_ADDRESS");
        address teamBeneficiary = vm.envAddress("TEAM_BENEFICIARY_ADDRESS");
        address swapRouter = vm.envAddress("SWAP_ROUTER_ADDRESS");
        address wrappedNative = vm.envAddress("WRAPPED_NATIVE_ADDRESS");

        vm.startBroadcast();

        // 1. Deploy SERAToken (no minting happens yet)
        SERAToken token = new SERAToken();
        console.log("SERAToken:", address(token));

        // 2. Deploy StakingVault
        StakingVault stakingVault = new StakingVault(address(token), owner);
        console.log("StakingVault:", address(stakingVault));

        // 3. Deploy Treasury
        Treasury treasury = new Treasury(address(token), swapRouter, wrappedNative, owner);
        console.log("Treasury:", address(treasury));

        // 4. Deploy VestingWallet for team (1yr cliff + 4yr vest)
        VestingWallet teamVesting = new VestingWallet(
            teamBeneficiary,
            uint64(block.timestamp + TEAM_CLIFF),
            TEAM_VESTING_DURATION
        );
        console.log("TeamVesting:", address(teamVesting));

        // 5. Distribute tokens to all recipients
        token.distribute(publicSale, address(stakingVault), address(treasury), address(teamVesting));
        console.log("Tokens distributed");

        // 6. Configure cross-references
        stakingVault.setTreasury(address(treasury));
        treasury.setStakingVault(address(stakingVault));
        console.log("Cross-references configured");

        // 7. Start staking emission (tokens are already in vault)
        stakingVault.startEmissionFromBalance(token.STAKING_ALLOCATION(), STAKING_DURATION);
        console.log("Staking emission started");

        vm.stopBroadcast();

        // Summary
        console.log("");
        console.log("=== Deployment Complete ===");
        console.log("SERAToken:", address(token));
        console.log("StakingVault:", address(stakingVault));
        console.log("Treasury:", address(treasury));
        console.log("TeamVesting:", address(teamVesting));
    }
}
