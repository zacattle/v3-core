// SPDX-License-Identifier: BUSL-1.1
pragma solidity >=0.5.0;

import './FullMath.sol';
import './SqrtPriceMath.sol';

/// @title Computes the result of a swap within ticks 计算交换之后的结果
/// @notice Contains methods for computing the result of a swap within a single tick price range, i.e., a single tick.
library SwapMath {
    /// @notice Computes the result of swapping some amount in, or amount out, given the parameters of the swap
    /// @notice 计算交换结果，
    /// @dev The fee, plus the amount in, will never exceed the amount remaining if the swap's `amountSpecified` is positive
    /// @param sqrtRatioCurrentX96 The current sqrt price of the pool 当前价格
    /// @param sqrtRatioTargetX96 The price that cannot be exceeded, from which the direction of the swap is inferred 价格限制 防止滑点的价格限制
    /// @param liquidity The usable liquidity 流动性
    /// @param amountRemaining How much input or output amount is remaining to be swapped in/out 需要兑换的量（注入或得到）
    /// @param feePips The fee taken from the input amount, expressed in hundredths of a bip 输入金额的手续费费率，以百分之一bip表示 比如
    /// @return sqrtRatioNextX96 The price after swapping the amount in/out, not to exceed the price target 交换之后的价格
    /// @return amountIn The amount to be swapped in, of either token0 or token1, based on the direction of the swap //注入的代币金额 可能是token0也可能是token1 依赖交换方向
    /// @return amountOut The amount to be received, of either token0 or token1, based on the direction of the swap // 得到的代币金额 可能是token0也可能是token1 依赖交换方向
    /// @return feeAmount The amount of input that will be taken as a fee 手续费金额
    function computeSwapStep(
        uint160 sqrtRatioCurrentX96,
        uint160 sqrtRatioTargetX96,
        uint128 liquidity,
        int256 amountRemaining,
        uint24 feePips
    ) internal pure returns (uint160 sqrtRatioNextX96, uint256 amountIn, uint256 amountOut, uint256 feeAmount) {
        bool zeroForOne = sqrtRatioCurrentX96 >= sqrtRatioTargetX96; // 价格下降，表示用token0兑换token1
        bool exactIn = amountRemaining >= 0; //表示用户注入代币token0
        // 表示用户注入代币（可能是token0也可能是token1，依赖交换方向） 金额是amountRemaining
        if (exactIn) {
            // 注入的金额（扣除手续费后），向下取整，保证注入的金额足够
            uint256 amountRemainingLessFee = FullMath.mulDiv(uint256(amountRemaining), 1e6 - feePips, 1e6);
            // 达到指定价格限制时，最多能够兑换出的代币金额
            // zeroForOne = true 表示价格下降，表示用token0兑换token1,此时注入的是token0
            amountIn = zeroForOne
                ? SqrtPriceMath.getAmount0Delta(sqrtRatioTargetX96, sqrtRatioCurrentX96, liquidity, true)
                : SqrtPriceMath.getAmount1Delta(sqrtRatioCurrentX96, sqrtRatioTargetX96, liquidity, true);
            // 达到指定价格限制时，如果不能满足amountRemainingLessFee金额的兑换需求，也就是说达到sqrtRatioTargetX96价格也只能完成部分兑换
            // 最终的价格停留到限制价格，完成部分兑换
            if (amountRemainingLessFee >= amountIn) sqrtRatioNextX96 = sqrtRatioTargetX96;
            else
                // 达到指定价格限制时，已经超过需要的兑换金额amountRemainingLessFee，也就是说不用达到限制价格就能完成全部兑换
                // 所以根据兑换的金额得到最终的价格
                sqrtRatioNextX96 = SqrtPriceMath.getNextSqrtPriceFromInput(
                    sqrtRatioCurrentX96,
                    liquidity,
                    amountRemainingLessFee,
                    zeroForOne
                );
        } else {
            // amountRemaining为负值时，表示用户想要得到amountRemaining金额的代币（可能是token0也可能是token1，依赖交换方向） 金额是amountRemaining，
            // 搭配如果 zeroForOne = true，表示价格下降，表示用token0兑换token1, 则表示想要得到token1，即想要得到amountRemaining金额的token1
            // 此时表示在到达限制价格时，能够兑换得到最大的代币金额
            amountOut = zeroForOne
                ? SqrtPriceMath.getAmount1Delta(sqrtRatioTargetX96, sqrtRatioCurrentX96, liquidity, false)
                : SqrtPriceMath.getAmount0Delta(sqrtRatioCurrentX96, sqrtRatioTargetX96, liquidity, false);
            // 价格区间内 amountOut：最多能够获得的token1数量，此时表示不能满足获得amountRemaining金额的token1，也就是部分满足
            if (uint256(-amountRemaining) >= amountOut) sqrtRatioNextX96 = sqrtRatioTargetX96;
            else
                sqrtRatioNextX96 = SqrtPriceMath.getNextSqrtPriceFromOutput(
                    sqrtRatioCurrentX96,
                    liquidity,
                    uint256(-amountRemaining),
                    zeroForOne
                );
        }
        // max = true 表示价格区间，不能满足全部兑换需求，也就是部分满足
        bool max = sqrtRatioTargetX96 == sqrtRatioNextX96;

        // get the input/output amounts 价格下降，表示用token0兑换token1
        if (zeroForOne) {
            amountIn = max && exactIn
                ? amountIn //表示用户注入代币token0且只部分兑换,也就是用户注入amountRemaining金额的代币token0，但是只完成了amountIn的金额兑换
                : SqrtPriceMath.getAmount0Delta(sqrtRatioNextX96, sqrtRatioCurrentX96, liquidity, true); //表示用户注入代币token0且全部兑换

            amountOut = max && !exactIn
                ? amountOut // 表示用户得到代币token1且只部分兑换,也就是用户希望得到amountRemaining金额的代币token1，但是只完成了amountOut的金额兑换
                : SqrtPriceMath.getAmount1Delta(sqrtRatioNextX96, sqrtRatioCurrentX96, liquidity, false);
        } else {
            amountIn = max && exactIn
                ? amountIn
                : SqrtPriceMath.getAmount1Delta(sqrtRatioCurrentX96, sqrtRatioNextX96, liquidity, true);
            amountOut = max && !exactIn
                ? amountOut
                : SqrtPriceMath.getAmount0Delta(sqrtRatioCurrentX96, sqrtRatioNextX96, liquidity, false);
        }

        // cap the output amount to not exceed the remaining output amount
        // amountRemaining 为负数，即想要得到的代币金额amountRemaining，如果在价格区间内，满足了全部需求，且未达到价格边界
        if (!exactIn && amountOut > uint256(-amountRemaining)) {
            amountOut = uint256(-amountRemaining);
        }

        if (exactIn && sqrtRatioNextX96 != sqrtRatioTargetX96) {
            // amountRemaining 全部消耗掉（其中 amountIn = amountRemainingLessFee ）
            // we didn't reach the target, so take the remainder of the maximum input as fee
            feeAmount = uint256(amountRemaining) - amountIn;
        } else {
            // amountRemaining 部分消耗掉 只对消耗部分的token进行手续费计算
            feeAmount = FullMath.mulDivRoundingUp(amountIn, feePips, 1e6 - feePips);
        }
    }
}
