// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {FeePolicy} from "../../src/policy/FeePolicy.sol";
import {DiffBase} from "./DiffBase.sol";
import {DiffFeePolicy} from "./DiffFeePolicy.sol";

contract PolicyDiffTest is DiffBase {
    address private constant TARGET_POLICY = 0x1E3DbDc2aDF4d5fDd1efDFB9FF05e4154D0c00E8;
    FeePolicy private localPolicy;

    function setUp() public override {
        super.setUp();
        if (!forkReady) return;

        FeePolicy target = FeePolicy(TARGET_POLICY);
        address targetOwner = target.owner();
        FeePolicy implementation = new FeePolicy();
        vm.prank(targetOwner);
        ERC1967Proxy proxy = new ERC1967Proxy(address(implementation), abi.encodeCall(FeePolicy.init, ()));
        localPolicy = FeePolicy(address(proxy));

        vm.startPrank(targetOwner);
        localPolicy.updateFeeParams(DiffFeePolicy.readFees(target, true), DiffFeePolicy.readFees(target, false));
        localPolicy.updateAumFeePerc(target.perpSrAUMFeePerc(), target.perpJrAUMFeePerc());
        localPolicy.updateProtocolFeeConfig(target.protocolMaxOpFeePerc(), target.protocolFeeCollector());
        localPolicy.updateRebalanceParams(
            DiffFeePolicy.readDebasement(target, true), DiffFeePolicy.readDebasement(target, false)
        );
        vm.stopPrank();

        _assertSharedGetters(target);
    }

    function testFuzz_ComputeOpFees(bool isSr, bool isFlash, uint64 subPre, uint64 subPost, uint64 vmPre, uint64 vmPost)
        public
    {
        _requireFork();
        FeePolicy.OpFeeInput memory input = FeePolicy.OpFeeInput({
            isPerpSrOp: isSr,
            isFlashOp: isFlash,
            systemDeviation: FeePolicy.OpSystemChange({
                subDRPre: uint256(subPre) % 3e18,
                subDRPost: uint256(subPost) % 3e18,
                vmDRPre: uint256(vmPre) % 3e18,
                vmDRPost: uint256(vmPost) % 3e18
            })
        });
        _compareCall(
            "computeOpFees",
            TARGET_POLICY,
            address(localPolicy),
            abi.encodeWithSelector(FeePolicy.computeOpFees.selector, input),
            false
        );
    }

    function testFuzz_ComputeRebalanceVal(uint128 srTVL, uint128 jrTVL, uint64 ratioEntropy) public {
        _requireFork();
        uint256 targetRatio = 1e18 + uint256(ratioEntropy) % 18e18;
        _compareCall(
            "computeRebalanceVal",
            TARGET_POLICY,
            address(localPolicy),
            abi.encodeWithSelector(FeePolicy.computeRebalanceVal.selector, uint256(srTVL), uint256(jrTVL), targetRatio),
            false
        );
    }

    function _assertSharedGetters(FeePolicy target) private view {
        _assertGetter(target, "owner()");
        _assertGetter(target, "pendingOwner()");
        _assertGetter(target, "perpSrFees()");
        _assertGetter(target, "perpJrFees()");
        _assertGetter(target, "perpSrDebasement()");
        _assertGetter(target, "perpJrDebasement()");
        _assertGetter(target, "perpSrAUMFeePerc()");
        _assertGetter(target, "perpJrAUMFeePerc()");
        _assertGetter(target, "protocolMaxOpFeePerc()");
        _assertGetter(target, "protocolFeeCollector()");
    }

    function _assertGetter(FeePolicy target, string memory signature) private view {
        bytes memory callData = abi.encodeWithSelector(bytes4(keccak256(bytes(signature))));
        (bool targetOk, bytes memory targetData) = address(target).staticcall(callData);
        (bool localOk, bytes memory localData) = address(localPolicy).staticcall(callData);
        assertTrue(targetOk && localOk, signature);
        assertEq(targetData, localData, signature);
    }
}
