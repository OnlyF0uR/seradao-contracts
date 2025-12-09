// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {SERAToken} from "../src/SERAToken.sol";

contract SERATokenTest is Test {
    SERAToken public token;

    address public deployer = address(this);
    address public publicSale = address(0x1);
    address public stakingVault = address(0x2);
    address public treasury = address(0x3);
    address public teamVesting = address(0x4);
    address public alice = address(0x5);
    address public bob = address(0x6);

    function setUp() public {
        token = new SERAToken();
    }

    function test_InitialState() public view {
        assertEq(token.totalSupply(), 0);
        assertEq(token.deployer(), deployer);
        assertEq(token.distributed(), false);
    }

    function test_TokenMetadata() public view {
        assertEq(token.name(), "Sera");
        assertEq(token.symbol(), "SERA");
        assertEq(token.decimals(), 18);
    }

    function test_AllocationConstants() public view {
        assertEq(token.PUBLIC_SALE_ALLOCATION(), 400_000 * 1e18);
        assertEq(token.STAKING_ALLOCATION(), 250_000 * 1e18);
        assertEq(token.TREASURY_ALLOCATION(), 200_000 * 1e18);
        assertEq(token.TEAM_ALLOCATION(), 150_000 * 1e18);

        // Verify allocations sum to total
        uint256 totalAllocations = token.PUBLIC_SALE_ALLOCATION() +
            token.STAKING_ALLOCATION() +
            token.TREASURY_ALLOCATION() +
            token.TEAM_ALLOCATION();
        assertEq(totalAllocations, token.TOTAL_SUPPLY());
    }

    function test_Distribute() public {
        token.distribute(publicSale, stakingVault, treasury, teamVesting);

        assertEq(token.distributed(), true);
        assertEq(token.totalSupply(), token.TOTAL_SUPPLY());
        assertEq(token.balanceOf(publicSale), token.PUBLIC_SALE_ALLOCATION());
        assertEq(token.balanceOf(stakingVault), token.STAKING_ALLOCATION());
        assertEq(token.balanceOf(treasury), token.TREASURY_ALLOCATION());
        assertEq(token.balanceOf(teamVesting), token.TEAM_ALLOCATION());
    }

    function test_DistributeEmitsEvent() public {
        vm.expectEmit(true, true, true, true);
        emit SERAToken.TokensDistributed(publicSale, stakingVault, treasury, teamVesting);

        token.distribute(publicSale, stakingVault, treasury, teamVesting);
    }

    function test_DistributeOnlyDeployer() public {
        vm.prank(alice);
        vm.expectRevert(SERAToken.OnlyDeployer.selector);
        token.distribute(publicSale, stakingVault, treasury, teamVesting);
    }

    function test_DistributeOnlyOnce() public {
        token.distribute(publicSale, stakingVault, treasury, teamVesting);

        vm.expectRevert(SERAToken.AlreadyDistributed.selector);
        token.distribute(publicSale, stakingVault, treasury, teamVesting);
    }

    function test_DistributeZeroAddressReverts() public {
        vm.expectRevert(SERAToken.ZeroAddress.selector);
        token.distribute(address(0), stakingVault, treasury, teamVesting);

        vm.expectRevert(SERAToken.ZeroAddress.selector);
        token.distribute(publicSale, address(0), treasury, teamVesting);

        vm.expectRevert(SERAToken.ZeroAddress.selector);
        token.distribute(publicSale, stakingVault, address(0), teamVesting);

        vm.expectRevert(SERAToken.ZeroAddress.selector);
        token.distribute(publicSale, stakingVault, treasury, address(0));
    }

    function test_Transfer() public {
        token.distribute(publicSale, stakingVault, treasury, teamVesting);

        uint256 amount = 1000 * 1e18;

        vm.prank(publicSale);
        token.transfer(alice, amount);

        assertEq(token.balanceOf(alice), amount);
        assertEq(token.balanceOf(publicSale), token.PUBLIC_SALE_ALLOCATION() - amount);
    }

    function test_Delegation() public {
        token.distribute(publicSale, stakingVault, treasury, teamVesting);

        uint256 amount = 1000 * 1e18;

        vm.prank(publicSale);
        token.transfer(alice, amount);

        // Alice delegates to herself
        vm.prank(alice);
        token.delegate(alice);

        assertEq(token.getVotes(alice), amount);
    }

    function test_DelegationToAnother() public {
        token.distribute(publicSale, stakingVault, treasury, teamVesting);

        uint256 amount = 1000 * 1e18;

        vm.prank(publicSale);
        token.transfer(alice, amount);

        // Alice delegates to bob
        vm.prank(alice);
        token.delegate(bob);

        assertEq(token.getVotes(bob), amount);
        assertEq(token.getVotes(alice), 0);
    }
}
