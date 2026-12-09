// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Test} from "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {DeployBscTestnet} from "../script/DeployBscTestnet.s.sol";
import {DeployGenesisLocal} from "../script/DeployGenesisLocal.s.sol";
import {PairRouter} from "../src/router/PairRouter.sol";
import {IBondsManager} from "../src/interfaces/IBondsManager.sol";
import {PerpController} from "../src/controller/PerpController.sol";
import {MockERC20} from "./mocks/MockERC20.sol";
import {Inventory} from "../src/inventory/Inventory.sol";

contract BscMigrationTest is Test {
    DeployGenesisLocal.CoreDeployment internal core;
    DeployGenesisLocal.PeripheryDeployment internal edge;
    address constant ADMIN = address(0xB5C);

    function setUp() public {
        vm.chainId(97);
        vm.warp(1_800_000_000);
        vm.setEnv("BSC_TEST_DEPLOYER", vm.toString(ADMIN));
        (core, edge) = new DeployBscTestnet().run();
    }

    function testAssetUnitsGenesisAndPancakeTrade() public {
        assertEq(core.underlying.decimals(), 18);
        assertEq(edge.usd.decimals(), 18);
        assertEq(edge.usdVault.usdUnitAmt(), 1e18);
        assertEq(edge.usdVault.underlyingUnitAmt(), 1e18);
        assertEq(core.seeder.MIN_LOCKED_SHARES(), 1e18);
        assertEq(core.controller.valueCap(), 10 ether);
        assertEq(edge.jrVault.minRebalanceVal(), 0.001 ether);
        assertApproxEqAbs(edge.dexStrategy.referencePrice(address(core.underlying), address(edge.usd)), 80_000e18, 1e9);
        address user = makeAddr("trader");
        core.underlying.mint(user, 1 ether);
        vm.startPrank(user);
        core.underlying.approve(address(edge.dexStrategy), 1 ether);
        uint256 bought = edge.dexStrategy.trade(address(core.underlying), address(edge.usd), 1 ether);
        assertGt(bought, 79_000 ether);
        assertEq(edge.usd.balanceOf(user), bought);
        edge.usd.approve(address(edge.dexStrategy), bought);
        assertGt(edge.dexStrategy.trade(address(edge.usd), address(core.underlying), bought), 0.99 ether);
        vm.stopPrank();
    }

    function testBscInventoryInitializesWith18DecimalTokens() public {
        Inventory inventory = new Inventory(
            address(edge.usdVault),
            address(edge.usd),
            address(core.underlying),
            address(1),
            address(2),
            address(3),
            address(4),
            address(5),
            address(6)
        );
        assertEq(inventory.vault(), address(edge.usdVault));
    }

    function testPublicMainnetRefused() public {
        vm.chainId(56);
        DeployBscTestnet script = new DeployBscTestnet();
        vm.expectRevert(bytes("requires BSC testnet or local Anvil"));
        script.run();
    }

    function testTwoWalletsExitAliceFirst() public {
        _exercise(false);
    }

    function testTwoWalletsExitBobFirst() public {
        _exercise(true);
    }

    function _exercise(bool bobFirst) private {
        address alice = makeAddr("alice");
        address bob = makeAddr("bob");
        _enter(alice, 1e15);
        _enter(bob, 2e15);
        uint256[3] memory price = [uint256(82_000e18), 79_000e18, 84_000e18];
        for (uint256 i; i < price.length; ++i) {
            skip(7 days);
            core.underlyingOracle.setPrice(price[i]);
            core.controller.upkeep();
            core.underlying.mint(ADMIN, 0.1 ether);
            vm.startPrank(ADMIN);
            core.underlying.approve(address(core.manager), 0.1 ether);
            (IBondsManager.TokenAmount memory sr, IBondsManager.TokenAmount memory jr) =
                core.manager.deposit(core.issuer.latestBondInfo().bondID, 0.1 ether);
            IERC20(sr.token).approve(address(core.controller), sr.amount);
            IERC20(jr.token).approve(address(core.controller), jr.amount);
            core.controller
                .mint2(
                    PerpController.TokenAmount(sr.token, sr.amount),
                    PerpController.TokenAmount(jr.token, jr.amount),
                    0,
                    0
                );
            vm.stopPrank();
            if (i == 0) core.controller.rebalance();
        }
        core.controller.rollover();
        _exit(bobFirst ? bob : alice);
        _exit(bobFirst ? alice : bob);
    }

    function _enter(address user, uint256 amount) private {
        core.underlying.mint(user, amount);
        PairRouter.TargetDepositParams memory p;
        p.usdVault = address(edge.usdVault);
        p.underlyingVault = address(edge.jrVault);
        p.strategy = address(edge.dexStrategy);
        p.underlyingIn = amount;
        p.underlyingToTrade = amount / 4;
        p.jrUnderlyingIn = amount / 4;
        p.minUsdNotes = 1;
        p.minUnderlyingNotes = 1;
        p.maxSubDr = type(uint256).max;
        p.maxVmDr = type(uint256).max;
        p.healthCheck = true;
        vm.startPrank(user);
        core.underlying.approve(address(edge.pairRouter), amount);
        (bool ok, bytes memory response) = address(edge.pairRouter).call(abi.encodeWithSelector(bytes4(0x0176cb45), p));
        if (!ok) assembly ("memory-safe") { revert(add(response, 32), mload(response)) }
        (uint256 cash, uint256 junior,,,,) =
            abi.decode(response, (uint256, uint256, uint256, uint256, uint256, uint256));
        vm.stopPrank();
        assertGt(cash, 0);
        assertGt(junior, 0);
        assertEq(cash, edge.usdVault.balanceOf(user));
        assertEq(junior, edge.jrVault.balanceOf(user));
    }

    function _exit(address user) private {
        uint256 cash = edge.usdVault.balanceOf(user);
        uint256 junior = edge.jrVault.balanceOf(user);
        uint256 expectedUsd = cash * edge.usd.balanceOf(address(edge.usdVault)) / edge.usdVault.totalSupply();
        uint256 expectedSr = cash * core.perpSr.balanceOf(address(edge.usdVault)) / edge.usdVault.totalSupply();
        uint256 expectedBtc = cash * core.underlying.balanceOf(address(edge.usdVault)) / edge.usdVault.totalSupply()
            + junior * core.underlying.balanceOf(address(edge.jrVault)) / edge.jrVault.totalSupply();
        uint256 expectedJr = junior * core.perpJr.balanceOf(address(edge.jrVault)) / edge.jrVault.totalSupply();
        uint256 cashBefore = edge.usd.balanceOf(user);
        uint256 btcBefore = core.underlying.balanceOf(user);
        uint256 jrBefore = core.perpJr.balanceOf(user);
        uint256 srBefore = core.perpSr.balanceOf(user);
        vm.startPrank(user);
        edge.usdVault.redeemInKind(cash, expectedUsd, expectedSr, 0);
        edge.jrVault.redeem(junior);
        vm.stopPrank();
        assertEq(edge.usd.balanceOf(user) - cashBefore, expectedUsd);
        assertEq(core.underlying.balanceOf(user) - btcBefore, expectedBtc);
        assertEq(core.perpSr.balanceOf(user) - srBefore, expectedSr);
        assertEq(core.perpJr.balanceOf(user) - jrBefore, expectedJr);
        assertEq(edge.usdVault.balanceOf(user), 0);
        assertEq(edge.jrVault.balanceOf(user), 0);
    }
}
