// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {PerpBalancer} from "../../src/policy/PerpBalancer.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";

library DiffAllowlist {
    function isAllowed(bytes memory input, bool knownUnpairedPolicyRows) internal pure returns (bool) {
        if (input.length < 4) return false;
        bytes4 selector;
        assembly ("memory-safe") {
            selector := mload(add(input, 0x20))
        }

        if (selector == PerpBalancer.computePerpJrLiquidity.selector) {
            (PerpBalancer.ReserveData memory jr, PerpBalancer.PerpSrRolloverState memory state,) =
                abi.decode(_arguments(input), (PerpBalancer.ReserveData, PerpBalancer.PerpSrRolloverState, uint256));
            return _hasUnpairedStaleRow(state, jr.trancheData);
        }
        if (selector == PerpBalancer.computeRolloverPolicy.selector) {
            (PerpBalancer.PerpSrRolloverState memory state, uint256[] memory unpaired, uint256 available) =
                abi.decode(_arguments(input), (PerpBalancer.PerpSrRolloverState, uint256[], uint256));
            available;
            return knownUnpairedPolicyRows && state.staleSrTrs.length != 0 && unpaired.length == state.staleSrTrs.length;
        }
        if (selector == PerpBalancer.computePerpSrRolloverPlan.selector) {
            (
                PerpBalancer.ReserveData memory sr,
                PerpBalancer.ReserveData memory jr,
                address manager,
                uint32 minMaturitySec,
                uint256 reserved
            ) = abi.decode(
                _arguments(input), (PerpBalancer.ReserveData, PerpBalancer.ReserveData, address, uint32, uint256)
            );
            reserved;
            return _hasUnpairedStaleValue(sr.trancheData, jr.trancheData, manager, minMaturitySec);
        }
        return false;
    }

    function _hasUnpairedStaleRow(
        PerpBalancer.PerpSrRolloverState memory state,
        PerpBalancer.ReserveTrancheData[] memory jrRows
    ) private pure returns (bool) {
        for (uint256 i; i < state.staleSrTrs.length; ++i) {
            PerpBalancer.ReserveTrancheData memory stale = state.staleSrTrs[i];
            bool paired;
            for (uint256 j; j < jrRows.length; ++j) {
                if (jrRows[j].data.tranche == stale.data.counterpart) {
                    paired = true;
                    break;
                }
            }
            if (!paired) return true;
        }
        return false;
    }

    function _hasUnpairedStaleValue(
        PerpBalancer.ReserveTrancheData[] memory srRows,
        PerpBalancer.ReserveTrancheData[] memory jrRows,
        address manager,
        uint32 minMaturitySec
    ) private pure returns (bool) {
        for (uint256 i; i < srRows.length; ++i) {
            PerpBalancer.ReserveTrancheData memory sr = srRows[i];
            if (!sr.data.isSenior || sr.data.manager != manager || sr.data.secondsToMaturity > minMaturitySec) {
                continue;
            }
            uint256 pairedValue;
            uint256 pairedSr;
            bool matched;
            for (uint256 j; j < jrRows.length; ++j) {
                if (jrRows[j].data.tranche == sr.data.counterpart) {
                    matched = true;
                    if (jrRows[j].data.trancheSupply != 0 && sr.data.trancheSupply != 0) {
                        pairedValue = Math.mulDiv(jrRows[j].balance, sr.data.trancheClaim, jrRows[j].data.trancheSupply);
                        pairedSr = Math.mulDiv(jrRows[j].balance, sr.data.trancheSupply, jrRows[j].data.trancheSupply);
                    }
                    break;
                }
            }
            if (!matched) {
                if (sr.balance != 0) return true;
                continue;
            }
            if (sr.data.trancheSupply == 0) {
                if (sr.balance != 0) return true;
                continue;
            }
            uint256 srValue = Math.mulDiv(sr.balance, sr.data.trancheClaim, sr.data.trancheSupply, Math.Rounding.Ceil);
            if (pairedValue > srValue) pairedValue = srValue;
            if (sr.balance > pairedSr) return true;
            if (srValue > pairedValue) return true;
        }
        return false;
    }

    function _arguments(bytes memory input) private pure returns (bytes memory result) {
        result = new bytes(input.length - 4);
        for (uint256 i; i < result.length; ++i) {
            result[i] = input[i + 4];
        }
    }
}
