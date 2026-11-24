// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {Vm} from "forge-std/Vm.sol";
import {StdStorage, stdStorage} from "forge-std/StdStorage.sol";
import {FeePolicy} from "../../src/policy/FeePolicy.sol";
import {PerpBalancer} from "../../src/policy/PerpBalancer.sol";
import {IBondIssuerController, PerpController} from "../../src/controller/PerpController.sol";
import {PerpToken} from "../../src/perp/PerpToken.sol";
import {IPerpToken} from "../../src/interfaces/IPerpToken.sol";
import {DiffBase} from "./DiffBase.sol";
import {DiffFeePolicy} from "./DiffFeePolicy.sol";

contract ControllerDiffTest is DiffBase {
    using stdStorage for StdStorage;

    address private constant TARGET_CONTROLLER = 0x682F3a053B0260daD4EbEee3924B1618B330A200;
    address private constant MIRROR_HOLDER = address(0xA11CE);
    address private constant USER = address(0xBEEF);

    struct Observation {
        bool success;
        bytes returnData;
        int256[] userDeltas;
        int256 srSupplyDelta;
        int256 jrSupplyDelta;
        bytes reservesAfter;
        uint256[] collectedFees;
        uint256[] protocolFees;
        bytes32 logsHash;
    }

    PerpController private target;
    PerpController private local;
    PerpToken private localSr;
    PerpToken private localJr;
    address private targetSr;
    address private targetJr;
    address private underlying;
    address private targetOwner;
    address private targetKeeper;
    address private targetManager;
    StdStorage private _slots;

    function setUp() public override {
        super.setUp();
        if (!forkReady) return;
        _deployMirror();
        _copyReserveState();
        _copyControllerBalances();
        _copyLastRebalance();
        _assertSeeded();
    }

    function testFuzz_ControllerOperations(uint32 amountSeed, uint16 shareSeed) public {
        _requireFork();
        uint256 amount = uint256(amountSeed) % 1_000_000 + 1;
        uint256 sharePart = uint256(shareSeed) % 1_000 + 1;
        _prepareUnderlying(amount * 8 + 2_000_000_000);

        _run("flashMint2_sr", abi.encodeCall(PerpController.flashMint2, (amount, 0, 0, 0)));
        _run("flashMint2_jr", abi.encodeCall(PerpController.flashMint2, (0, amount, 0, 0)));
        _run("flashMint2_both", abi.encodeCall(PerpController.flashMint2, (amount, amount, 0, 0)));

        uint256 srRedeem = _shareAmount(targetSr, sharePart);
        uint256 jrRedeem = _shareAmount(targetJr, sharePart);
        _preparePerpShares(srRedeem, jrRedeem);
        _run("flashRedeem2_sr", abi.encodeCall(PerpController.flashRedeem2, (srRedeem, 0, 0)));
        _run("flashRedeem2_jr", abi.encodeCall(PerpController.flashRedeem2, (0, jrRedeem, 0)));
        _run("flashRedeem2_both", abi.encodeCall(PerpController.flashRedeem2, (srRedeem, jrRedeem, 0)));
        _run("redeem2", abi.encodeCall(PerpController.redeem2, (srRedeem, jrRedeem, 0)));

        _runMint2(amount);
        _runValueCapBoundary();
        _runRebalance();
        _runPausedOperations();
    }

    function _deployMirror() private {
        target = PerpController(TARGET_CONTROLLER);
        targetSr = target.perpSr();
        targetJr = target.perpJr();
        underlying = target.underlying();
        targetOwner = target.owner();
        targetKeeper = target.keeper();
        targetManager = IBondIssuerController(target.issuer()).bondsManager();

        FeePolicy targetPolicy = FeePolicy(target.feePolicy());
        FeePolicy policyImplementation = new FeePolicy();
        vm.prank(targetOwner);
        ERC1967Proxy policyProxy = new ERC1967Proxy(address(policyImplementation), abi.encodeCall(FeePolicy.init, ()));
        FeePolicy localPolicy = FeePolicy(address(policyProxy));
        vm.startPrank(targetOwner);
        localPolicy.updateFeeParams(
            DiffFeePolicy.readFees(targetPolicy, true), DiffFeePolicy.readFees(targetPolicy, false)
        );
        localPolicy.updateAumFeePerc(targetPolicy.perpSrAUMFeePerc(), targetPolicy.perpJrAUMFeePerc());
        localPolicy.updateProtocolFeeConfig(targetPolicy.protocolMaxOpFeePerc(), targetPolicy.protocolFeeCollector());
        localPolicy.updateRebalanceParams(
            DiffFeePolicy.readDebasement(targetPolicy, true), DiffFeePolicy.readDebasement(targetPolicy, false)
        );
        vm.stopPrank();

        localSr = new PerpToken("Mirror SR", "mSR", underlying, targetManager, address(0), false, targetOwner);
        localJr = new PerpToken("Mirror JR", "mJR", underlying, targetManager, address(0), true, targetOwner);
        PerpController implementation = new PerpController();
        vm.prank(targetOwner);
        ERC1967Proxy controllerProxy = new ERC1967Proxy(
            address(implementation),
            abi.encodeCall(PerpController.init, (underlying, address(localSr), address(localJr)))
        );
        local = PerpController(address(controllerProxy));

        vm.startPrank(targetOwner);
        localSr.updateController(address(local));
        localJr.updateController(address(local));
        local.updateFeePolicy(address(localPolicy));
        local.updatePerpBalancer(address(new PerpBalancer()));
        local.updateIssuer(target.issuer());
        local.setUnderlyingOracle();
        local.updateKeeper(targetKeeper);
        local.updateDRTargets(target.targetSystemRatio(), target.targetPerpJrVM());
        local.updateLiquidityThresholds(target.perpJrReservedUnderlyingAmt(), target.perpJrReservedUnderlyingPerc());
        local.updateMinCleanupVal(target.minCleanupVal());
        local.updateRolloverEligibility(target.minMaturitySec());
        local.updateRebalanceWindow(
            target.rebalanceFreqSec(), target.rebalanceWindowOffsetSec(), target.rebalanceWindowLengthSec()
        );
        vm.stopPrank();
        assertEq(local.underlyingOracle(), target.underlyingOracle(), "underlyingOracle");
        assertEq(local.targetSystemRatio(), target.targetSystemRatio(), "targetSystemRatio");
        assertEq(local.targetPerpJrVM(), target.targetPerpJrVM(), "targetPerpJrVM");
        assertEq(local.minMaturitySec(), target.minMaturitySec(), "minMaturitySec");
        assertEq(local.minCleanupVal(), target.minCleanupVal(), "minCleanupVal");
        assertEq(local.perpJrReservedUnderlyingAmt(), target.perpJrReservedUnderlyingAmt(), "reserved amount");
        assertEq(local.perpJrReservedUnderlyingPerc(), target.perpJrReservedUnderlyingPerc(), "reserved percentage");
        assertEq(local.valueCap(), target.valueCap(), "valueCap");
        assertEq(local.rebalanceFreqSec(), target.rebalanceFreqSec(), "rebalance frequency");
        assertEq(local.rebalanceWindowOffsetSec(), target.rebalanceWindowOffsetSec(), "rebalance offset");
        assertEq(local.rebalanceWindowLengthSec(), target.rebalanceWindowLengthSec(), "rebalance window length");

        vm.startPrank(targetKeeper);
        local.updateValueCap(target.valueCap());
        local.pauseUserOps(target.userOpsPaused());
        local.pauseSystemOps(target.systemOpsPaused());
        vm.stopPrank();
    }

    function _copyReserveState() private {
        _copyPerpReserve(targetSr, address(localSr));
        _copyPerpReserve(targetJr, address(localJr));
        deal(address(localSr), MIRROR_HOLDER, IPerpToken(targetSr).totalSupply(), true);
        deal(address(localJr), MIRROR_HOLDER, IPerpToken(targetJr).totalSupply(), true);
    }

    function _copyPerpReserve(address source, address destination) private {
        deal(underlying, destination, IERC20(underlying).balanceOf(source));
        address[] memory tranches = _reserveTranches(source);
        for (uint256 i; i < tranches.length; ++i) {
            vm.prank(address(local));
            PerpToken(destination).registerTranche(tranches[i]);
            deal(tranches[i], destination, IERC20(tranches[i]).balanceOf(source));
        }
    }

    function _copyControllerBalances() private {
        address[] memory srTranches = _reserveTranches(targetSr);
        address[] memory jrTranches = _reserveTranches(targetJr);
        address[] memory keys = new address[](3 + srTranches.length + jrTranches.length);
        keys[0] = underlying;
        keys[1] = targetSr;
        keys[2] = targetJr;
        for (uint256 i; i < srTranches.length; ++i) {
            keys[i + 3] = srTranches[i];
        }
        for (uint256 i; i < jrTranches.length; ++i) {
            keys[i + 3 + srTranches.length] = jrTranches[i];
        }

        for (uint256 i; i < keys.length; ++i) {
            address localKey = keys[i] == targetSr ? address(localSr) : keys[i] == targetJr ? address(localJr) : keys[i];
            uint256 tokenBalance = IERC20(keys[i]).balanceOf(address(target));
            deal(localKey, address(local), tokenBalance, false);
            _slots.target(address(local))
                .sig("collectedFeeBal(address)")
                .with_key(localKey)
                .checked_write(target.collectedFeeBal(keys[i]));
            _slots.target(address(local))
                .sig("protocolFeeBals(address)")
                .with_key(localKey)
                .checked_write(target.protocolFeeBals(keys[i]));
        }
    }

    function _reserveTranches(address perp) private view returns (address[] memory tranches) {
        PerpBalancer.ReserveData memory reserve = IPerpToken(perp).reserveData();
        tranches = new address[](reserve.trancheData.length);
        for (uint256 i; i < tranches.length; ++i) {
            tranches[i] = reserve.trancheData[i].data.tranche;
        }
    }

    function _copyLastRebalance() private {
        bytes32 slot = bytes32(uint256(13));
        uint256 packed = uint256(vm.load(address(local), slot));
        uint256 timestampMask = uint256(type(uint64).max) << 192;
        uint256 updated = (packed & ~timestampMask) | (uint256(target.lastRebalanceTimestampSec()) << 192);
        vm.store(address(local), slot, bytes32(updated));
    }

    function _assertSeeded() private view {
        assertEq(_systemState(address(target)), _systemState(address(local)), "systemReserveState seed mismatch");
    }

    function _systemState(address controller) private view returns (bytes memory) {
        (
            PerpController.SystemState memory state,
            PerpBalancer.ReserveData memory sr,
            PerpBalancer.ReserveData memory jr
        ) = PerpController(controller).systemReserveState();
        return abi.encode(state, sr, jr);
    }

    function _prepareUnderlying(uint256 amount) private {
        deal(underlying, USER, amount, true);
        vm.startPrank(USER);
        IERC20(underlying).approve(address(target), type(uint256).max);
        IERC20(underlying).approve(address(local), type(uint256).max);
        vm.stopPrank();
    }

    function _preparePerpShares(uint256 srAmount, uint256 jrAmount) private {
        deal(targetSr, USER, srAmount, true);
        deal(address(localSr), USER, srAmount, true);
        deal(targetJr, USER, jrAmount, true);
        deal(address(localJr), USER, jrAmount, true);
    }

    function _shareAmount(address perp, uint256 part) private view returns (uint256) {
        uint256 amount = IPerpToken(perp).totalSupply() * part / 10_000;
        return amount == 0 ? 1 : amount;
    }

    function _runMint2(uint256 amount) private {
        PerpController.BondInfo memory latest = target.latestBondInfo();
        require(latest.srTranche != address(0) && latest.jrTranche != address(0), "target latest pair missing");
        if (local.latestBondInfo().srTranche == address(0)) {
            vm.prank(USER);
            local.mint2(PerpController.TokenAmount(address(0), 0), PerpController.TokenAmount(address(0), 0), 0, 0);
        }

        uint256 trAmount = amount % 100 + 1;
        if (local.userOpsPaused()) {
            vm.prank(targetKeeper);
            local.pauseUserOps(false);
        }
        deal(latest.srTranche, USER, trAmount, true);
        deal(latest.jrTranche, USER, trAmount, true);
        vm.startPrank(USER);
        IERC20(latest.srTranche).approve(address(target), type(uint256).max);
        IERC20(latest.srTranche).approve(address(local), type(uint256).max);
        IERC20(latest.jrTranche).approve(address(target), type(uint256).max);
        IERC20(latest.jrTranche).approve(address(local), type(uint256).max);
        vm.stopPrank();
        _run(
            "mint2_latest_pair",
            abi.encodeCall(
                PerpController.mint2,
                (
                    PerpController.TokenAmount(latest.srTranche, trAmount),
                    PerpController.TokenAmount(latest.jrTranche, trAmount),
                    0,
                    0
                )
            )
        );
        if (target.userOpsPaused()) {
            vm.prank(targetKeeper);
            local.pauseUserOps(true);
        }
    }

    function _runValueCapBoundary() private {
        uint256 amount = target.valueCap() + 1;
        _prepareUnderlying(amount);
        _run("value_cap_at", abi.encodeCall(PerpController.flashMint2, (target.valueCap(), 0, 0, 0)));
        _run("value_cap_over", abi.encodeCall(PerpController.flashMint2, (amount, 0, 0, 0)));
    }

    function _runRebalance() private {
        (uint64 windowStart,) = target.rebalanceWindow(block.timestamp);
        uint256 timestamp = uint256(windowStart) + 1;
        uint256 earliest = uint256(target.lastRebalanceTimestampSec()) + target.rebalanceFreqSec();
        while (timestamp < earliest) timestamp += target.rebalanceFreqSec();
        vm.warp(timestamp);
        _run("rebalance", abi.encodeCall(PerpController.rebalance, ()));
    }

    function _runPausedOperations() private {
        vm.startPrank(targetKeeper);
        target.pauseUserOps(true);
        local.pauseUserOps(true);
        vm.stopPrank();
        _run("paused_flashMint2", abi.encodeCall(PerpController.flashMint2, (1, 0, 0, 0)));

        vm.startPrank(targetKeeper);
        target.pauseSystemOps(true);
        local.pauseSystemOps(true);
        vm.stopPrank();
        _run("paused_rebalance", abi.encodeCall(PerpController.rebalance, ()));
    }

    function _run(string memory caseName, bytes memory input) private {
        _assertSeeded();
        uint256 snapshot = vm.snapshotState();
        Observation memory targetObs = _execute(address(target), targetSr, targetJr, true, input);
        require(vm.revertToState(snapshot), "target snapshot restore failed");
        Observation memory localObs = _execute(address(local), address(localSr), address(localJr), false, input);
        require(vm.revertToState(snapshot), "local snapshot restore failed");

        bytes memory targetReturn = abi.encode(
            targetObs.userDeltas,
            targetObs.srSupplyDelta,
            targetObs.jrSupplyDelta,
            targetObs.reservesAfter,
            targetObs.collectedFees,
            targetObs.protocolFees,
            targetObs.logsHash
        );
        bytes memory localReturn = abi.encode(
            localObs.userDeltas,
            localObs.srSupplyDelta,
            localObs.jrSupplyDelta,
            localObs.reservesAfter,
            localObs.collectedFees,
            localObs.protocolFees,
            localObs.logsHash
        );
        _compareResult(
            string.concat("controller_", caseName),
            input,
            Obs(targetObs.success, abi.encode(targetObs.returnData, targetReturn)),
            Obs(localObs.success, abi.encode(localObs.returnData, localReturn)),
            false
        );
    }

    function _execute(address controller, address sr, address jr, bool targetSide, bytes memory input)
        private
        returns (Observation memory result)
    {
        uint256[] memory beforeBalances = _userBalances(sr, jr);
        uint256 srSupplyBefore = IPerpToken(sr).totalSupply();
        uint256 jrSupplyBefore = IPerpToken(jr).totalSupply();
        vm.recordLogs();
        vm.prank(USER);
        (result.success, result.returnData) = controller.call(input);
        Vm.Log[] memory logs = vm.getRecordedLogs();

        uint256[] memory afterBalances = _userBalances(sr, jr);
        result.userDeltas = new int256[](beforeBalances.length);
        for (uint256 i; i < beforeBalances.length; ++i) {
            result.userDeltas[i] = _delta(afterBalances[i], beforeBalances[i]);
        }
        result.srSupplyDelta = _delta(IPerpToken(sr).totalSupply(), srSupplyBefore);
        result.jrSupplyDelta = _delta(IPerpToken(jr).totalSupply(), jrSupplyBefore);
        result.reservesAfter = abi.encode(IPerpToken(sr).reserveData(), IPerpToken(jr).reserveData());
        (result.collectedFees, result.protocolFees) = _feeBalances(targetSide);
        result.logsHash = _logsHash(logs);
    }

    function _userBalances(address sr, address jr) private view returns (uint256[] memory balances) {
        address[] memory tranches = _reserveTranches(targetSr);
        balances = new uint256[](3 + tranches.length);
        balances[0] = IERC20(underlying).balanceOf(USER);
        balances[1] = IERC20(sr).balanceOf(USER);
        balances[2] = IERC20(jr).balanceOf(USER);
        for (uint256 i; i < tranches.length; ++i) {
            balances[i + 3] = IERC20(tranches[i]).balanceOf(USER);
        }
    }

    function _feeBalances(bool targetSide)
        private
        view
        returns (uint256[] memory collected, uint256[] memory protocol)
    {
        address[] memory tranches = _reserveTranches(targetSr);
        collected = new uint256[](3 + tranches.length);
        protocol = new uint256[](3 + tranches.length);
        for (uint256 i; i < collected.length; ++i) {
            address targetKey = i == 0 ? underlying : i == 1 ? targetSr : i == 2 ? targetJr : tranches[i - 3];
            address key = targetSide
                ? targetKey
                : targetKey == targetSr ? address(localSr) : targetKey == targetJr ? address(localJr) : targetKey;
            PerpController controller = targetSide ? target : local;
            collected[i] = controller.collectedFeeBal(key);
            protocol[i] = controller.protocolFeeBals(key);
        }
    }

    function _logsHash(Vm.Log[] memory logs) private view returns (bytes32) {
        bytes[] memory normalized = new bytes[](logs.length);
        for (uint256 i; i < logs.length; ++i) {
            bytes32[] memory topics = new bytes32[](logs[i].topics.length);
            for (uint256 j; j < topics.length; ++j) {
                topics[j] = _normalizeWord(logs[i].topics[j]);
            }
            normalized[i] = abi.encode(_normalizeAddress(logs[i].emitter), topics, _normalizeData(logs[i].data));
        }
        return keccak256(abi.encode(normalized));
    }

    function _normalizeData(bytes memory data) private view returns (bytes memory) {
        for (uint256 i; i + 32 <= data.length; i += 32) {
            bytes32 word;
            assembly ("memory-safe") {
                word := mload(add(add(data, 0x20), i))
            }
            word = _normalizeWord(word);
            assembly ("memory-safe") {
                mstore(add(add(data, 0x20), i), word)
            }
        }
        return data;
    }

    function _normalizeWord(bytes32 word) private view returns (bytes32) {
        if ((uint256(word) >> 160) != 0) return word;
        address value = address(uint160(uint256(word)));
        address normalized = _normalizeAddress(value);
        return normalized == value ? word : bytes32(uint256(uint160(normalized)));
    }

    function _normalizeAddress(address value) private view returns (address) {
        if (value == TARGET_CONTROLLER || value == address(local)) return address(0xC01);
        if (value == targetSr || value == address(localSr)) return address(0x5A1);
        if (value == targetJr || value == address(localJr)) return address(0x5A2);
        return value;
    }

    function _delta(uint256 afterValue, uint256 beforeValue) private pure returns (int256) {
        return afterValue >= beforeValue ? int256(afterValue - beforeValue) : -int256(beforeValue - afterValue);
    }
}
