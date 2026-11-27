// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

struct Range {
    uint256 lower;
    uint256 upper;
}

struct DRSlippage {
    Range subDR;
    Range vmDR;
}

struct FeePerc {
    uint256 totalFeePerc;
    uint256 protocolFeePerc;
}

struct TokenAmount {
    address token;
    uint256 amount;
}

struct ReserveAmounts {
    uint256 underlyingAmt;
    TokenAmount[] trancheAmts;
}

struct BondInfo {
    address manager;
    bytes32 bondID;
    address srTranche;
    address jrTranche;
}

interface IRouterController {
    function underlying() external view returns (address);
    function perpSr() external view returns (address);
    function perpJr() external view returns (address);
    function systemDeviations() external view returns (uint256 subDR, uint256 vmDR);
    function latestBondInfo() external view returns (BondInfo memory);
    function upkeep() external;

    function flashMint2(uint256, uint256, uint256, uint256)
        external
        returns (uint256, uint256, FeePerc memory, FeePerc memory);
    function flashRedeem2(uint256, uint256, uint256) external returns (uint256, FeePerc memory, FeePerc memory);
    function mint2(TokenAmount calldata, TokenAmount calldata, uint256, uint256)
        external
        returns (uint256, uint256, FeePerc memory, FeePerc memory);
    function redeem2(uint256, uint256, uint256)
        external
        returns (ReserveAmounts memory, ReserveAmounts memory, FeePerc memory, FeePerc memory);
}

interface IRouterBondsManager {
    function deposit(bytes32 bondID, uint256 underlyingAmt)
        external
        returns (TokenAmount memory srTrAmt, TokenAmount memory jrTrAmt);
    function redeem(bytes32 bondID, uint256 srAmtAvail, uint256 jrAmtAvail)
        external
        returns (uint256 underlyingAmtReturned, TokenAmount memory srTrAmt, TokenAmount memory jrTrAmt);
    function tranches(bytes32 bondID) external view returns (address srTranche, address jrTranche);
}

interface IRouterTranche {
    function manager() external view returns (address);
    function bondID() external view returns (bytes32);
}

/// @notice Stateless user-facing composition layer for the Perp Controller and BondsManager.
/// @dev Behavior is derived from pinned target black-box call traces. The Router deliberately
///      performs the post-state DR check after returning assets; a failure still reverts the
///      complete transaction atomically.
contract Router {
    using SafeERC20 for IERC20;

    error SlippageExceededLimit();
    error UnexpectedAsset();

    function flashMint2(
        address controller,
        uint256 underlyingAmtIntoPerpSr,
        uint256 underlyingAmtIntoPerpJr,
        uint256 minPerpSrAmtOut,
        uint256 minPerpJrAmtOut,
        DRSlippage calldata drSlippage
    )
        external
        returns (uint256 perpSrAmt, uint256 perpJrAmt, FeePerc memory perpSrFeePerc, FeePerc memory perpJrFeePerc)
    {
        IRouterController c = IRouterController(controller);
        IERC20 underlyingToken = IERC20(c.underlying());
        uint256 underlyingAmt = underlyingAmtIntoPerpSr + underlyingAmtIntoPerpJr;
        underlyingToken.safeTransferFrom(msg.sender, address(this), underlyingAmt);
        _approveIfNeeded(underlyingToken, controller, underlyingAmt);

        (perpSrAmt, perpJrAmt, perpSrFeePerc, perpJrFeePerc) =
            c.flashMint2(underlyingAmtIntoPerpSr, underlyingAmtIntoPerpJr, minPerpSrAmtOut, minPerpJrAmtOut);
        _transferToken(c.perpSr(), msg.sender, perpSrAmt);
        _transferToken(c.perpJr(), msg.sender, perpJrAmt);
        _checkDR(c, drSlippage);
    }

    function flashRedeem2(
        address controller,
        uint256 perpSrAmtIn,
        uint256 perpJrAmtIn,
        uint256 minUnderlyingAmtOut,
        DRSlippage calldata drSlippage
    ) external returns (uint256 underlyingAmt, FeePerc memory perpSrFeePerc, FeePerc memory perpJrFeePerc) {
        IRouterController c = IRouterController(controller);
        IERC20 underlyingToken = IERC20(c.underlying());
        _pullPerps(c, perpSrAmtIn, perpJrAmtIn);
        (underlyingAmt, perpSrFeePerc, perpJrFeePerc) = c.flashRedeem2(perpSrAmtIn, perpJrAmtIn, minUnderlyingAmtOut);
        if (underlyingAmt != 0) underlyingToken.safeTransfer(msg.sender, underlyingAmt);
        _checkDR(c, drSlippage);
    }

    function mint2(
        address controller,
        TokenAmount calldata srTrAmtIn,
        TokenAmount calldata jrTrAmtIn,
        uint256 minPerpSrAmtOut,
        uint256 minPerpJrAmtOut,
        DRSlippage calldata drSlippage
    )
        external
        returns (uint256 perpSrAmt, uint256 perpJrAmt, FeePerc memory perpSrFeePerc, FeePerc memory perpJrFeePerc)
    {
        IERC20 srTranche = IERC20(srTrAmtIn.token);
        IERC20 jrTranche = IERC20(jrTrAmtIn.token);
        srTranche.safeTransferFrom(msg.sender, address(this), srTrAmtIn.amount);
        jrTranche.safeTransferFrom(msg.sender, address(this), jrTrAmtIn.amount);
        _approveIfNeeded(srTranche, controller, srTrAmtIn.amount);
        _approveIfNeeded(jrTranche, controller, jrTrAmtIn.amount);

        IRouterController c = IRouterController(controller);
        (perpSrAmt, perpJrAmt, perpSrFeePerc, perpJrFeePerc) =
            c.mint2(srTrAmtIn, jrTrAmtIn, minPerpSrAmtOut, minPerpJrAmtOut);
        _transferToken(c.perpSr(), msg.sender, perpSrAmt);
        _transferToken(c.perpJr(), msg.sender, perpJrAmt);
        _checkDR(c, drSlippage);
    }

    function redeem2(
        address controller,
        uint256 perpSrAmtIn,
        uint256 perpJrAmtIn,
        uint256 minValOut,
        DRSlippage calldata drSlippage
    )
        external
        returns (
            ReserveAmounts memory returnedPerpSrReserveAmounts,
            ReserveAmounts memory returnedPerpJrReserveAmounts,
            FeePerc memory perpSrFeePerc,
            FeePerc memory perpJrFeePerc
        )
    {
        IRouterController c = IRouterController(controller);
        _pullPerps(c, perpSrAmtIn, perpJrAmtIn);
        (returnedPerpSrReserveAmounts, returnedPerpJrReserveAmounts, perpSrFeePerc, perpJrFeePerc) =
            c.redeem2(perpSrAmtIn, perpJrAmtIn, minValOut);
        _transferReserveAmounts(c.underlying(), returnedPerpSrReserveAmounts, msg.sender);
        _transferReserveAmounts(c.underlying(), returnedPerpJrReserveAmounts, msg.sender);
        _checkDR(c, drSlippage);
    }

    function redeem3(
        address controller,
        uint256 perpSrAmtIn,
        uint256 perpJrAmtIn,
        uint256 minValOut,
        DRSlippage calldata drSlippage
    ) external returns (uint256 underlyingAmtOut, TokenAmount[] memory returnedTranches) {
        IRouterController c = IRouterController(controller);
        address underlying = c.underlying();
        _pullPerps(c, perpSrAmtIn, perpJrAmtIn);
        (ReserveAmounts memory srAmounts, ReserveAmounts memory jrAmounts,,) =
            c.redeem2(perpSrAmtIn, perpJrAmtIn, minValOut);

        _redeemTrancheRows(srAmounts.trancheAmts);
        _redeemTrancheRows(jrAmounts.trancheAmts);

        underlyingAmtOut = IERC20(underlying).balanceOf(address(this));
        if (underlyingAmtOut != 0) IERC20(underlying).safeTransfer(msg.sender, underlyingAmtOut);
        returnedTranches = _returnTrancheBalances(srAmounts.trancheAmts, jrAmounts.trancheAmts, msg.sender);
        _checkDR(c, drSlippage);
    }

    function trancheAndMint(
        address controller,
        uint256 underlyingAmtIn,
        uint256 minPerpSrAmtOut,
        uint256 minPerpJrAmtOut,
        bool mintPerpSr,
        bool mintPerpJr,
        bool doUpkeep,
        DRSlippage calldata drSlippage
    )
        external
        returns (
            uint256 perpSrAmtOut,
            uint256 perpJrAmtOut,
            TokenAmount memory returnedSrTr,
            TokenAmount memory returnedJrTr
        )
    {
        IRouterController c = IRouterController(controller);
        IERC20 underlyingToken = IERC20(c.underlying());
        underlyingToken.safeTransferFrom(msg.sender, address(this), underlyingAmtIn);
        if (doUpkeep) c.upkeep();

        BondInfo memory bond = c.latestBondInfo();
        _approveIfNeeded(underlyingToken, bond.manager, underlyingAmtIn);
        (TokenAmount memory srTrAmt, TokenAmount memory jrTrAmt) =
            IRouterBondsManager(bond.manager).deposit(bond.bondID, underlyingAmtIn);

        TokenAmount memory srMint = TokenAmount(srTrAmt.token, mintPerpSr ? srTrAmt.amount : 0);
        TokenAmount memory jrMint = TokenAmount(jrTrAmt.token, mintPerpJr ? jrTrAmt.amount : 0);
        _approveIfNeeded(IERC20(srMint.token), controller, srMint.amount);
        _approveIfNeeded(IERC20(jrMint.token), controller, jrMint.amount);
        (perpSrAmtOut, perpJrAmtOut,,) = c.mint2(srMint, jrMint, minPerpSrAmtOut, minPerpJrAmtOut);

        _transferToken(c.perpSr(), msg.sender, perpSrAmtOut);
        _transferToken(c.perpJr(), msg.sender, perpJrAmtOut);
        returnedSrTr = TokenAmount(srTrAmt.token, mintPerpSr ? 0 : srTrAmt.amount);
        returnedJrTr = TokenAmount(jrTrAmt.token, mintPerpJr ? 0 : jrTrAmt.amount);
        _transferToken(returnedSrTr.token, msg.sender, returnedSrTr.amount);
        _transferToken(returnedJrTr.token, msg.sender, returnedJrTr.amount);
        _checkDR(c, drSlippage);
    }

    function _pullPerps(IRouterController c, uint256 perpSrAmtIn, uint256 perpJrAmtIn) private {
        IERC20(c.perpSr()).safeTransferFrom(msg.sender, address(this), perpSrAmtIn);
        IERC20(c.perpJr()).safeTransferFrom(msg.sender, address(this), perpJrAmtIn);
    }

    function _transferReserveAmounts(address underlying, ReserveAmounts memory amounts, address recipient) private {
        if (amounts.underlyingAmt != 0) IERC20(underlying).safeTransfer(recipient, amounts.underlyingAmt);
        for (uint256 i; i < amounts.trancheAmts.length; ++i) {
            _transferToken(amounts.trancheAmts[i].token, recipient, amounts.trancheAmts[i].amount);
        }
    }

    function _redeemTrancheRows(TokenAmount[] memory trancheAmts) private {
        for (uint256 i; i < trancheAmts.length; ++i) {
            IRouterTranche tranche = IRouterTranche(trancheAmts[i].token);
            IRouterBondsManager manager = IRouterBondsManager(tranche.manager());
            bytes32 bondID = tranche.bondID();
            (address srTranche, address jrTranche) = manager.tranches(bondID);
            if (trancheAmts[i].token != srTranche && trancheAmts[i].token != jrTranche) revert UnexpectedAsset();
            manager.redeem(
                bondID, IERC20(srTranche).balanceOf(address(this)), IERC20(jrTranche).balanceOf(address(this))
            );
        }
    }

    function _returnTrancheBalances(
        TokenAmount[] memory srTrancheAmts,
        TokenAmount[] memory jrTrancheAmts,
        address recipient
    ) private returns (TokenAmount[] memory result) {
        TokenAmount[] memory buffer = new TokenAmount[](srTrancheAmts.length + jrTrancheAmts.length);
        uint256 count;
        for (uint256 i; i < srTrancheAmts.length; ++i) {
            count = _returnOneTranche(srTrancheAmts[i].token, recipient, buffer, count);
        }
        for (uint256 i; i < jrTrancheAmts.length; ++i) {
            count = _returnOneTranche(jrTrancheAmts[i].token, recipient, buffer, count);
        }
        assembly ("memory-safe") {
            mstore(buffer, count)
        }
        return buffer;
    }

    function _returnOneTranche(address token, address recipient, TokenAmount[] memory buffer, uint256 count)
        private
        returns (uint256)
    {
        uint256 amount = IERC20(token).balanceOf(address(this));
        if (amount == 0) return count;
        buffer[count] = TokenAmount(token, amount);
        IERC20(token).safeTransfer(recipient, amount);
        return count + 1;
    }

    function _approveIfNeeded(IERC20 token, address spender, uint256 amount) private {
        if (token.allowance(address(this), spender) < amount) token.forceApprove(spender, type(uint256).max);
    }

    function _transferToken(address token, address recipient, uint256 amount) private {
        if (amount != 0) IERC20(token).safeTransfer(recipient, amount);
    }

    function _checkDR(IRouterController controller, DRSlippage calldata drSlippage) private view {
        (uint256 subDR, uint256 vmDR) = controller.systemDeviations();
        if (
            subDR < drSlippage.subDR.lower || subDR > drSlippage.subDR.upper || vmDR < drSlippage.vmDR.lower
                || vmDR > drSlippage.vmDR.upper
        ) revert SlippageExceededLimit();
    }
}
