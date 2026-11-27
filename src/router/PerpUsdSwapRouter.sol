// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

struct SwapRouterFeePerc {
    uint256 totalFeePerc;
    uint256 protocolFeePerc;
}

interface IPerpUsdSwapController {
    function flashMint2(uint256, uint256, uint256, uint256)
        external
        returns (uint256, uint256, SwapRouterFeePerc memory, SwapRouterFeePerc memory);
    function flashRedeem2(uint256, uint256, uint256)
        external
        returns (uint256, SwapRouterFeePerc memory, SwapRouterFeePerc memory);
}

interface IPerpUsdDexStrategy {
    function isHealthy() external view returns (bool);
    function trade(address sellToken, address buyToken, uint256 sellAmt) external returns (uint256 buyAmt);
}

/// @notice Stateless composition layer between Perp, USD, the Controller and a DEX strategy.
/// @dev Call order, zero-input behavior and allowance policy are derived from pinned target
///      black-box traces. In particular, the target does not refund a strategy's partial-fill
///      residuals from this Router.
contract PerpUsdSwapRouter {
    using SafeERC20 for IERC20;

    error SlippageTooHigh();
    error SwapUnavailable();

    function swapPerpToUsd(
        address perp,
        address usd,
        address underlying,
        address perpController,
        address dexStrategy,
        uint256 perpAmtIn,
        uint256 minUsdOut,
        bool isPerpSrVault,
        bool healthCheck
    ) external returns (uint256 usdAmtOut) {
        _checkHealth(dexStrategy, healthCheck);

        IERC20 perpToken = IERC20(perp);
        IERC20 underlyingToken = IERC20(underlying);
        perpToken.safeTransferFrom(msg.sender, address(this), perpAmtIn);
        _approveIfNeeded(perpToken, perpController, perpAmtIn);
        _approveIfNeeded(underlyingToken, dexStrategy, type(uint256).max);

        uint256 underlyingAmt;
        if (isPerpSrVault) {
            (underlyingAmt,,) = IPerpUsdSwapController(perpController).flashRedeem2(perpAmtIn, 0, 0);
        } else {
            (underlyingAmt,,) = IPerpUsdSwapController(perpController).flashRedeem2(0, perpAmtIn, 0);
        }
        usdAmtOut = IPerpUsdDexStrategy(dexStrategy).trade(underlying, usd, underlyingAmt);
        if (usdAmtOut < minUsdOut) revert SlippageTooHigh();
        IERC20(usd).safeTransfer(msg.sender, usdAmtOut);
    }

    function swapUsdToPerp(
        address usd,
        address perp,
        address underlying,
        address perpController,
        address dexStrategy,
        uint256 usdAmtIn,
        uint256 minPerpOut,
        bool isPerpSrVault,
        bool healthCheck
    ) external returns (uint256 perpAmtOut) {
        _checkHealth(dexStrategy, healthCheck);

        IERC20 usdToken = IERC20(usd);
        IERC20 underlyingToken = IERC20(underlying);
        usdToken.safeTransferFrom(msg.sender, address(this), usdAmtIn);
        _approveIfNeeded(usdToken, dexStrategy, usdAmtIn);
        _approveIfNeeded(underlyingToken, perpController, type(uint256).max);

        uint256 underlyingAmt = IPerpUsdDexStrategy(dexStrategy).trade(usd, underlying, usdAmtIn);
        uint256 perpSrAmt;
        uint256 perpJrAmt;
        if (isPerpSrVault) {
            (perpSrAmt, perpJrAmt,,) = IPerpUsdSwapController(perpController).flashMint2(underlyingAmt, 0, 0, 0);
            perpAmtOut = perpSrAmt;
        } else {
            (perpSrAmt, perpJrAmt,,) = IPerpUsdSwapController(perpController).flashMint2(0, underlyingAmt, 0, 0);
            perpAmtOut = perpJrAmt;
        }
        if (perpAmtOut < minPerpOut) revert SlippageTooHigh();
        IERC20(perp).safeTransfer(msg.sender, perpAmtOut);
    }

    function _checkHealth(address strategy, bool healthCheck) private view {
        if (healthCheck && !IPerpUsdDexStrategy(strategy).isHealthy()) revert SwapUnavailable();
    }

    function _approveIfNeeded(IERC20 token, address spender, uint256 required) private {
        if (token.allowance(address(this), spender) < required) token.forceApprove(spender, type(uint256).max);
    }
}
