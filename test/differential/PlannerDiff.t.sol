// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {PerpBalancer} from "../../src/policy/PerpBalancer.sol";
import {DiffBase} from "./DiffBase.sol";
import {DiffAllowlist} from "./DiffAllowlist.sol";

contract PlannerDiffTest is DiffBase {
    address private constant TARGET_BALANCER = 0x30333a6B8744a1203D060E108dDC8C155059aCbf;
    address private constant MANAGER = 0xe8c13955caED9c009fd2b335A10986407958fde3;
    address private constant OTHER_MANAGER = address(0xB0B);
    uint32 private constant MIN_MATURITY = 604_800;
    address private constant TOKEN_A = address(0x111);
    address private constant TOKEN_B = address(0x112);
    address private constant TOKEN_F = address(0x121);
    address private constant TOKEN_G = address(0x122);

    struct Scenario {
        PerpBalancer.ReserveData sr;
        PerpBalancer.ReserveData jr;
        PerpBalancer.PerpSrRolloverState state;
        uint256[] unpaired;
        address manager;
        uint32 minMaturity;
        uint256 reserved;
        uint256 available;
        uint256 rebalanceValue;
        bool hasUnpaired;
    }

    PerpBalancer private localBalancer;

    function setUp() public override {
        super.setUp();
        localBalancer = new PerpBalancer();
    }

    function testFuzz_ComputeSystemRebalancePlan(bytes32 seed) public {
        _requireFork();
        Scenario memory s = _scenario(seed);
        _compareCall(
            "computeSystemRebalancePlan",
            TARGET_BALANCER,
            address(localBalancer),
            abi.encodeWithSelector(PerpBalancer.computeSystemRebalancePlan.selector, s.sr, s.rebalanceValue),
            false
        );
    }

    function testFuzz_ComputePerpSrRolloverState(bytes32 seed) public {
        _requireFork();
        Scenario memory s = _scenario(seed);
        _compareCall(
            "computePerpSrRolloverState",
            TARGET_BALANCER,
            address(localBalancer),
            abi.encodeWithSelector(PerpBalancer.computePerpSrRolloverState.selector, s.sr, s.minMaturity, s.manager),
            false
        );
    }

    function testFuzz_ComputePerpJrLiquidity(bytes32 seed) public {
        _requireFork();
        Scenario memory s = _scenario(seed);
        bytes memory input =
            abi.encodeWithSelector(PerpBalancer.computePerpJrLiquidity.selector, s.jr, s.state, s.reserved);
        _compareCall(
            "computePerpJrLiquidity",
            TARGET_BALANCER,
            address(localBalancer),
            input,
            DiffAllowlist.isAllowed(input, s.hasUnpaired)
        );
    }

    function testFuzz_ComputeRolloverPolicy(bytes32 seed) public {
        _requireFork();
        Scenario memory s = _scenario(seed);
        bytes memory input =
            abi.encodeWithSelector(PerpBalancer.computeRolloverPolicy.selector, s.state, s.unpaired, s.available);
        _compareCall(
            "computeRolloverPolicy",
            TARGET_BALANCER,
            address(localBalancer),
            input,
            DiffAllowlist.isAllowed(input, s.hasUnpaired)
        );
    }

    function testFuzz_ComputeBackupRolloverPolicy(bytes32 seed) public {
        _requireFork();
        Scenario memory s = _scenario(seed);
        _compareCall(
            "computeBackupRolloverPolicy",
            TARGET_BALANCER,
            address(localBalancer),
            abi.encodeWithSelector(PerpBalancer.computeBackupRolloverPolicy.selector, s.state, s.available),
            false
        );
    }

    function testFuzz_ComputePerpSrRolloverPlan(bytes32 seed) public {
        _requireFork();
        Scenario memory s = _scenario(seed);
        bytes memory input = abi.encodeWithSelector(
            PerpBalancer.computePerpSrRolloverPlan.selector, s.sr, s.jr, s.manager, s.minMaturity, s.reserved
        );
        _compareCall(
            "computePerpSrRolloverPlan",
            TARGET_BALANCER,
            address(localBalancer),
            input,
            DiffAllowlist.isAllowed(input, s.hasUnpaired)
        );
    }

    function testSurvey_computeSystemRebalancePlan() public {
        _runSurvey("computeSystemRebalancePlan", PerpBalancer.computeSystemRebalancePlan.selector);
    }

    function testSurvey_computePerpSrRolloverState() public {
        _runSurvey("computePerpSrRolloverState", PerpBalancer.computePerpSrRolloverState.selector);
    }

    function testSurvey_computePerpJrLiquidity() public {
        _runSurvey("computePerpJrLiquidity", PerpBalancer.computePerpJrLiquidity.selector);
    }

    function testSurvey_computeRolloverPolicy() public {
        _runSurvey("computeRolloverPolicy", PerpBalancer.computeRolloverPolicy.selector);
    }

    function testSurvey_computeBackupRolloverPolicy() public {
        _runSurvey("computeBackupRolloverPolicy", PerpBalancer.computeBackupRolloverPolicy.selector);
    }

    function testSurvey_computePerpSrRolloverPlan() public {
        _runSurvey("computePerpSrRolloverPlan", PerpBalancer.computePerpSrRolloverPlan.selector);
    }

    function _runSurvey(string memory functionName, bytes4 selector) private {
        uint256 runs = _surveyRuns();
        _resetDiffResults();
        uint256 matches;
        uint256 mismatches;
        uint256 allowlisted;
        uint256[4] memory categoryCounts;
        uint256[4] memory firstSeedCounts;

        for (uint256 i; i < runs; ++i) {
            bytes32 seed = keccak256(abi.encode(i));
            Scenario memory s = _scenario(seed);
            bytes memory input = _surveyInput(selector, s);
            bool isAllowlisted = DiffAllowlist.isAllowed(input, s.hasUnpaired);
            (Obs memory targetObs, Obs memory localObs) = diffCall(TARGET_BALANCER, address(localBalancer), input);
            (bool matched, bool wasAllowlisted) =
                _recordSurveyResult(functionName, input, targetObs, localObs, isAllowlisted);
            if (matched) {
                ++matches;
            } else if (wasAllowlisted) {
                ++allowlisted;
            } else {
                ++mismatches;
                (string memory category, string memory details) = _mismatchCategory(targetObs, localObs);
                uint256 categoryIndex = _categoryIndex(targetObs, localObs);
                ++categoryCounts[categoryIndex];
                if (firstSeedCounts[categoryIndex] < 3) {
                    ++firstSeedCounts[categoryIndex];
                    emit log_string(string.concat(
                            "DIFF_SURVEY_MISMATCH function=",
                            functionName,
                            " seed=",
                            _toHex(abi.encodePacked(seed)),
                            " category=",
                            category,
                            " ",
                            details
                        ));
                }
            }
        }

        emit log_string(string.concat(
                "DIFF_SURVEY ",
                functionName,
                " match=",
                vm.toString(matches),
                " mismatch=",
                vm.toString(mismatches),
                " allowlisted=",
                vm.toString(allowlisted)
            ));
        _logSurveyCategory(functionName, "target-revert/local-ok", categoryCounts[0]);
        _logSurveyCategory(functionName, "local-revert/target-ok", categoryCounts[1]);
        _logSurveyCategory(functionName, "both-ok-different-return", categoryCounts[2]);
        _logSurveyCategory(functionName, "both-revert-different-data", categoryCounts[3]);
    }

    function _surveyInput(bytes4 selector, Scenario memory s) private pure returns (bytes memory input) {
        if (selector == PerpBalancer.computeSystemRebalancePlan.selector) {
            return abi.encodeWithSelector(selector, s.sr, s.rebalanceValue);
        }
        if (selector == PerpBalancer.computePerpSrRolloverState.selector) {
            return abi.encodeWithSelector(selector, s.sr, s.minMaturity, s.manager);
        }
        if (selector == PerpBalancer.computePerpJrLiquidity.selector) {
            return abi.encodeWithSelector(selector, s.jr, s.state, s.reserved);
        }
        if (selector == PerpBalancer.computeRolloverPolicy.selector) {
            return abi.encodeWithSelector(selector, s.state, s.unpaired, s.available);
        }
        if (selector == PerpBalancer.computeBackupRolloverPolicy.selector) {
            return abi.encodeWithSelector(selector, s.state, s.available);
        }
        if (selector == PerpBalancer.computePerpSrRolloverPlan.selector) {
            return abi.encodeWithSelector(selector, s.sr, s.jr, s.manager, s.minMaturity, s.reserved);
        }
        revert("unknown planner selector");
    }

    function _categoryIndex(Obs memory targetObs, Obs memory localObs) private pure returns (uint256) {
        if (!targetObs.success && localObs.success) return 0;
        if (targetObs.success && !localObs.success) return 1;
        if (targetObs.success) return 2;
        return 3;
    }

    function _logSurveyCategory(string memory functionName, string memory category, uint256 count) private {
        emit log_string(string.concat(
                "DIFF_SURVEY_CATEGORY function=", functionName, " category=", category, " count=", vm.toString(count)
            ));
    }

    function test_Round18_BackupDirectMatchesTarget() public {
        _requireFork();
        PerpBalancer.PerpSrRolloverState memory state = _round18State();
        bytes memory input = abi.encodeWithSelector(PerpBalancer.computeBackupRolloverPolicy.selector, state, 1_199);
        _compareCall("round18_backup_direct", TARGET_BALANCER, address(localBalancer), input, false);
    }

    function test_Round14_BackupExecutionVectorsMatchTarget() public {
        _requireFork();
        PerpBalancer.PerpSrRolloverState memory state = _round14State();
        for (uint256 available; available <= 2_000; available += 500) {
            bytes memory input =
                abi.encodeWithSelector(PerpBalancer.computeBackupRolloverPolicy.selector, state, available);
            _compareCall("round14_backup_execution", TARGET_BALANCER, address(localBalancer), input, false);
        }
    }

    function test_Round18_RolloverStateMatchesTarget() public {
        _requireFork();
        PerpBalancer.ReserveData memory reserves = _round18SrReserves();
        bytes memory input =
            abi.encodeWithSelector(PerpBalancer.computePerpSrRolloverState.selector, reserves, MIN_MATURITY, MANAGER);
        _compareCall("round18_rollover_state", TARGET_BALANCER, address(localBalancer), input, false);
    }

    function test_Round18_SystemRebalanceMatchesTarget() public {
        _requireFork();
        bytes memory input =
            abi.encodeWithSelector(PerpBalancer.computeSystemRebalancePlan.selector, _round18SystemReserves(), 399);
        _compareCall("round18_system_rebalance", TARGET_BALANCER, address(localBalancer), input, false);
    }

    function test_Round18_UnpairedStaleRowsAreNarrowlyAllowlisted() public {
        _requireFork();
        PerpBalancer.ReserveData memory sr = _round18SrReserves();
        PerpBalancer.ReserveData memory jr;
        jr.trancheData = new PerpBalancer.ReserveTrancheData[](0);
        for (uint256 available = 1_000; available <= 5_000; available += 4_000) {
            jr.underlyingBal = available;
            bytes memory input = abi.encodeWithSelector(
                PerpBalancer.computePerpSrRolloverPlan.selector, sr, jr, MANAGER, MIN_MATURITY, 0
            );
            _compareCall(
                "round18_unpaired_stale_rows",
                TARGET_BALANCER,
                address(localBalancer),
                input,
                DiffAllowlist.isAllowed(input, true)
            );
        }
    }

    function _scenario(bytes32 seed) private view returns (Scenario memory s) {
        uint256 root = uint256(seed);
        uint256 srCount = root % 4 + 1;
        s.manager = (root & 1) == 0 ? MANAGER : OTHER_MANAGER;
        s.minMaturity = MIN_MATURITY;
        s.reserved = root % 1e15;
        s.available = uint256(keccak256(abi.encode(seed, "available"))) % 1e15;
        s.rebalanceValue = uint256(keccak256(abi.encode(seed, "rebalance"))) % 1e15;
        s.sr.underlyingBal = uint256(keccak256(abi.encode(seed, "sr-idle"))) % 1e15;
        s.jr.underlyingBal = uint256(keccak256(abi.encode(seed, "jr-idle"))) % 1e15;
        s.sr.trancheData = new PerpBalancer.ReserveTrancheData[](srCount);

        PerpBalancer.ReserveTrancheData[] memory jrTemp = new PerpBalancer.ReserveTrancheData[](4);
        uint256 jrCount;
        for (uint256 i; i < srCount; ++i) {
            uint256 h = uint256(keccak256(abi.encode(seed, i)));
            uint256 supply = h % 1e15 + 1;
            uint256 balance = uint256(keccak256(abi.encode(seed, i, "balance"))) % (supply + 1);
            uint256 value = uint256(keccak256(abi.encode(seed, i, "value"))) % 1e15;
            uint64 maturity = uint64(h % 3_000_001);
            if (i == 0 && h % 4 == 0) maturity = MIN_MATURITY;
            bytes32 bondID = bytes32(uint256(i + 1));
            address tranche = address(uint160(0x1000 + i));
            PerpBalancer.ReserveTrancheData memory srRow =
                _row(bondID, tranche, s.manager, maturity, supply, balance, value, _ratio(h), true);
            s.sr.trancheData[i] = srRow;

            bool paired = h % 5 != 0;
            if (paired) {
                jrTemp[jrCount++] = _row(
                    bondID,
                    address(uint160(0x2000 + i)),
                    s.manager,
                    maturity,
                    supply == 0 ? 1 : supply,
                    balance,
                    value,
                    _ratio(h >> 4),
                    false
                );
            }
        }
        uint256 extra = root % 5 == 0 && jrCount < 4 ? 1 : 0;
        if (extra != 0) {
            jrTemp[jrCount++] = _row(
                bytes32(root ^ type(uint256).max),
                address(0x2fff),
                s.manager,
                uint64(root % 3_000_001),
                1,
                0,
                0,
                5e17,
                false
            );
        }
        s.jr.trancheData = new PerpBalancer.ReserveTrancheData[](jrCount);
        for (uint256 i; i < jrCount; ++i) {
            s.jr.trancheData[i] = jrTemp[i];
        }

        s.state = localBalancer.computePerpSrRolloverState(s.sr, s.minMaturity, s.manager);
        (,, s.unpaired) = localBalancer.computePerpJrLiquidity(s.jr, s.state, s.reserved);
        s.hasUnpaired = _missingStalePair(s.sr.trancheData, s.jr.trancheData, s.manager, s.minMaturity);
    }

    function _missingStalePair(
        PerpBalancer.ReserveTrancheData[] memory srRows,
        PerpBalancer.ReserveTrancheData[] memory jrRows,
        address manager,
        uint32 minMaturity
    ) private pure returns (bool) {
        for (uint256 i; i < srRows.length; ++i) {
            PerpBalancer.ReserveTrancheData memory sr = srRows[i];
            if (!sr.data.isSenior || sr.data.manager != manager || sr.data.secondsToMaturity > minMaturity) continue;
            bool paired;
            for (uint256 j; j < jrRows.length; ++j) {
                if (jrRows[j].data.bondID == sr.data.bondID && !jrRows[j].data.isSenior) paired = true;
            }
            if (!paired) return true;
        }
        return false;
    }

    function _ratio(uint256 entropy) private pure returns (uint64) {
        return uint64(1e15 + entropy % 999_000_000_000_000_001);
    }

    function _row(
        bytes32 bondID,
        address tranche,
        address manager,
        uint64 maturity,
        uint256 supply,
        uint256 balance,
        uint256 value,
        uint64 valueRatio,
        bool senior
    ) private pure returns (PerpBalancer.ReserveTrancheData memory row) {
        row.data.trancheSupply = supply;
        row.data.trancheClaim = value;
        row.data.totalClaim = value;
        row.data.underlyingOpenPrice = 2e18;
        row.data.secondsToMaturity = maturity;
        row.data.trancheRatio = 5e17;
        row.data.valueRatio = valueRatio;
        row.data.bondID = bondID;
        row.data.isSenior = senior;
        row.data.tranche = tranche;
        row.data.counterpart = address(0x333);
        row.data.manager = manager;
        row.balance = balance;
        row.value = value;
    }

    function _round18State() private pure returns (PerpBalancer.PerpSrRolloverState memory state) {
        state.staleUnderlyingBal = 100;
        state.totalStaleVal = 600;
        state.staleSrTrs = new PerpBalancer.ReserveTrancheData[](2);
        state.staleSrTrs[0] = _round18Row(bytes32(uint256(11)), TOKEN_A, 200, 1_000, 200, 5e17, true);
        state.staleSrTrs[1] = _round18Row(bytes32(uint256(12)), TOKEN_B, 100, 600, 300, 5e17, true);
        state.freshSrTrs = new PerpBalancer.ReserveTrancheData[](2);
        state.freshSrTrs[0] = _round18Row(bytes32(uint256(21)), TOKEN_F, 1_000, 1, 0, 4e17, true);
        state.freshSrTrs[1] = _round18Row(bytes32(uint256(22)), TOKEN_G, 2_000, 1, 0, 5e17, true);
    }

    function _round14State() private pure returns (PerpBalancer.PerpSrRolloverState memory state) {
        state.staleUnderlyingBal = 100;
        state.totalStaleVal = 600;
        state.staleSrTrs = new PerpBalancer.ReserveTrancheData[](2);
        state.staleSrTrs[0] = _round18Row(bytes32(uint256(11)), TOKEN_A, 100, 1_000, 200, 5e17, true);
        state.staleSrTrs[1] = _round18Row(bytes32(uint256(12)), TOKEN_B, 200, 600, 300, 5e17, true);
        state.freshSrTrs = new PerpBalancer.ReserveTrancheData[](2);
        state.freshSrTrs[0] = _round18Row(bytes32(uint256(21)), TOKEN_F, 1_000, 1, 0, 4e17, true);
        state.freshSrTrs[1] = _round18Row(bytes32(uint256(22)), TOKEN_G, 2_000, 1, 0, 5e17, true);
    }

    function _round18SrReserves() private pure returns (PerpBalancer.ReserveData memory reserves) {
        reserves.underlyingBal = 100;
        reserves.trancheData = new PerpBalancer.ReserveTrancheData[](4);
        reserves.trancheData[0] = _round18Row(bytes32(uint256(11)), TOKEN_A, 200, 1_000, 200, 5e17, true);
        reserves.trancheData[1] = _round18Row(bytes32(uint256(12)), TOKEN_B, 100, 600, 300, 5e17, true);
        reserves.trancheData[2] = _round18Row(bytes32(uint256(22)), TOKEN_G, 2_000_000, 1, 0, 5e17, true);
        reserves.trancheData[3] = _round18Row(bytes32(uint256(21)), TOKEN_F, 1_000_000, 1, 0, 5e17, true);
    }

    function _round18SystemReserves() private pure returns (PerpBalancer.ReserveData memory reserves) {
        reserves.underlyingBal = 100;
        reserves.trancheData = new PerpBalancer.ReserveTrancheData[](2);
        reserves.trancheData[0] = _round18Row(bytes32(uint256(11)), TOKEN_A, 200, 1_000, 200, 5e17, true);
        reserves.trancheData[1] = _round18Row(bytes32(uint256(12)), TOKEN_B, 100, 600, 300, 5e17, true);
    }

    function _round18Row(
        bytes32 bondID,
        address tranche,
        uint64 maturity,
        uint256 balance,
        uint256 value,
        uint64 valueRatio,
        bool senior
    ) private pure returns (PerpBalancer.ReserveTrancheData memory row) {
        return _row(bondID, tranche, MANAGER, maturity, balance, balance, value, valueRatio, senior);
    }
}
