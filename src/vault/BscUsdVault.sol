// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {UsdVault} from "./UsdVault.sol";

/// @notice USD vault implementation for a fresh BSC deployment with two 18-decimal assets.
contract BscUsdVault is UsdVault {
    function _usdDecimals() internal pure override returns (uint8) {
        return 18;
    }

    function _underlyingDecimals() internal pure override returns (uint8) {
        return 18;
    }
}
