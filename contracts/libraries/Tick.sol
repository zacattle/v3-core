// SPDX-License-Identifier: BUSL-1.1
pragma solidity >=0.5.0 <0.8.0;

import './LowGasSafeMath.sol';
import './SafeCast.sol';

import './TickMath.sol';
import './LiquidityMath.sol';

/// @title Tick
/// @notice Contains functions for managing tick processes and relevant calculations
library Tick {
    using LowGasSafeMath for int256;
    using SafeCast for int256;

    // info stored for each initialized individual tick 每个已初始化的tick存储的信息
    struct Info {
        // the total position liquidity that references this tick
        // 关联当前tick的所有流动性liquidity，此处为什么是uint128（大小够用且和能够实现和下面一个128变量打包存储）
        uint128 liquidityGross;
        // amount of net liquidity added (subtracted) when tick is crossed from left to right (right to left),
        // 跨越当前tick时流动性变化,存在正负值，程序中通过价格方向手动控制总流动性的增减 查看UniswapV3Pool#swap方法751行
        int128 liquidityNet;
        // fee growth per unit of liquidity on the _other_ side of this tick (relative to the current tick)
        // only has relative meaning, not absolute — the value depends on when the tick is initialized
        /** 
        tick外部的 每单位流动性手续费（手续费/当时的总流动性）
        在一个用户价格区间[tickLower, tickUpper]内部中，用户应得的手续费 = 用户提供的流动性金额 * 每单位流动性手续费（价格区间内）
        每次跨过tick时，无论是tickLower还是tickUpper，都会更新该字段
        举例：当前价格是50，总流动性1000，这事得全局每单位流动性手续费10/2000(已积累的手续费之和) LP用户(流动性提供者)在价格区间[40,60]提供流动性1000，
        因为此时价格50在[40,60]价格区间内，此时会在用户的tickLower的feeGrowthOutside0X128中记录这时的单位流动性手续费10/2000， 
        也就说此时如果有用户通过swap方法进行代币兑换支付手续费后，LP用户(流动性提供者)用户就应该根据其提供的流动性金额大小占总流动性的比例分得相应比例的手续费
        比如用户通过swap方法进行代币兑换支付手续费是20，因为此时的流动性总额是2000（1000+1000），如果兑换后价格没有超过tickUpper，那么LP用户(流动性提供者)用户
        应该分的的手续费就是20/2000 * 1000 = 10,但不会记录到tickUpper，只会加到更新全局每单位流动性手续费（10/2000+20/2000），此时的每单位流动性手续费是20/2000，
        如果兑换过程中价格经过tickUpper，此时会更新用户的tickUpper的feeGrowthOutside0X128，假如此时是（10/2000+20/2000），其同时也是此时的全局每单位流动性手续费累计值
        那么LP用户(流动性提供者)在提取手续费的时候会通过计算tickLower，tickUpper，和用户提供的流动性计算：（（10/2000+20/2000）- 10/2000）* 1000 = 20/2000 * 1000 = 10
        简单描述：tickLower保存的是开始提供流动性时的总手续费金额，tickUpper结束提供流动时的总手续费金额，LP用户应得手续费 = 差值 * LP提供的流动性的占比
        */
        uint256 feeGrowthOutside0X128;
        uint256 feeGrowthOutside1X128;
        // the cumulative tick value on the other side of the tick 时间加权tick累计值（相对概念）
        int56 tickCumulativeOutside;
        // the seconds per unit of liquidity on the _other_ side of this tick (relative to the current tick)
        // only has relative meaning, not absolute — the value depends on when the tick is initialized
        // 每单位流动性秒数
        uint160 secondsPerLiquidityOutsideX128;
        // the seconds spent on the other side of the tick (relative to the current tick)
        // only has relative meaning, not absolute — the value depends on when the tick is initialized
        //
        uint32 secondsOutside;
        // true iff the tick is initialized, i.e. the value is exactly equivalent to the expression liquidityGross != 0
        // these 8 bits are set to prevent fresh sstores when crossing newly initialized ticks
        bool initialized;
    }

    /// @notice Derives max liquidity per tick from given tick spacing
    /// @notice 根据tick spacing得到没2个tick之间最大的流动性
    /// @dev Executed within the pool constructor
    /// @param tickSpacing The amount of required tick separation, realized in multiples of `tickSpacing`
    ///     e.g., a tickSpacing of 3 requires ticks to be initialized every 3rd tick i.e., ..., -6, -3, 0, 3, 6, ...
    /// @return The max liquidity per tick
    function tickSpacingToMaxLiquidityPerTick(int24 tickSpacing) internal pure returns (uint128) {
        int24 minTick = (TickMath.MIN_TICK / tickSpacing) * tickSpacing;
        int24 maxTick = (TickMath.MAX_TICK / tickSpacing) * tickSpacing;
        uint24 numTicks = uint24((maxTick - minTick) / tickSpacing) + 1;
        return type(uint128).max / numTicks;
    }

    /// @notice Retrieves fee growth data 得到价格区间内手续费信息
    /// @param self The mapping containing all tick information for initialized ticks tick数组信息
    /// @param tickLower The lower tick boundary of the position 价格区间低位
    /// @param tickUpper The upper tick boundary of the position 价格区间高位
    /// @param tickCurrent The current tick 当前tick
    /// @param feeGrowthGlobal0X128 The all-time global fee growth, per unit of liquidity, in token0 token0全局手续费累积（左移128位）
    /// @param feeGrowthGlobal1X128 The all-time global fee growth, per unit of liquidity, in token1 token1全局手续费累积（左移128位）
    /// @return feeGrowthInside0X128 The all-time fee growth in token0, per unit of liquidity, inside the position's tick boundaries 价格区间内token0手续费累积（左移128位）
    /// @return feeGrowthInside1X128 The all-time fee growth in token1, per unit of liquidity, inside the position's tick boundaries 价格区间内token1手续费累积（左移128位）
    function getFeeGrowthInside(
        mapping(int24 => Tick.Info) storage self,
        int24 tickLower,
        int24 tickUpper,
        int24 tickCurrent,
        uint256 feeGrowthGlobal0X128,
        uint256 feeGrowthGlobal1X128
    ) internal view returns (uint256 feeGrowthInside0X128, uint256 feeGrowthInside1X128) {
        Info storage lower = self[tickLower];
        Info storage upper = self[tickUpper];

        // calculate fee growth below
        uint256 feeGrowthBelow0X128;
        uint256 feeGrowthBelow1X128;
        if (tickCurrent >= tickLower) {
            feeGrowthBelow0X128 = lower.feeGrowthOutside0X128;
            feeGrowthBelow1X128 = lower.feeGrowthOutside1X128;
        } else {
            feeGrowthBelow0X128 = feeGrowthGlobal0X128 - lower.feeGrowthOutside0X128;
            feeGrowthBelow1X128 = feeGrowthGlobal1X128 - lower.feeGrowthOutside1X128;
        }

        // calculate fee growth above
        uint256 feeGrowthAbove0X128;
        uint256 feeGrowthAbove1X128;
        if (tickCurrent < tickUpper) {
            feeGrowthAbove0X128 = upper.feeGrowthOutside0X128;
            feeGrowthAbove1X128 = upper.feeGrowthOutside1X128;
        } else {
            feeGrowthAbove0X128 = feeGrowthGlobal0X128 - upper.feeGrowthOutside0X128;
            feeGrowthAbove1X128 = feeGrowthGlobal1X128 - upper.feeGrowthOutside1X128;
        }

        feeGrowthInside0X128 = feeGrowthGlobal0X128 - feeGrowthBelow0X128 - feeGrowthAbove0X128;
        feeGrowthInside1X128 = feeGrowthGlobal1X128 - feeGrowthBelow1X128 - feeGrowthAbove1X128;
    }

    /// @notice Updates a tick and returns true if the tick was flipped from initialized to uninitialized, or vice versa
    /// @notice 返回tick状态是否翻转，tick从初始化到未初始化，或者从未初始化到初始化
    /// @param self The mapping containing all tick information for initialized ticks tick数组
    /// @param tick The tick that will be updated 待更新的tick
    /// @param tickCurrent The current tick 当前tick
    /// @param liquidityDelta A new amount of liquidity to be added (subtracted) when tick is crossed from left to right (right to left) 流动性变化值
    /// @param feeGrowthGlobal0X128 The all-time global fee growth, per unit of liquidity, in token0 token0外部累计手续费
    /// @param feeGrowthGlobal1X128 The all-time global fee growth, per unit of liquidity, in token1 token1外部累计手续费
    /// @param secondsPerLiquidityCumulativeX128 The all-time seconds per max(1, liquidity) of the pool 单位流动性秒数
    /// @param tickCumulative The tick * time elapsed since the pool was first initialized 时间加权tick(tick*时间增量)
    /// @param time The current block timestamp cast to a uint32 当前区块时间戳
    /// @param upper true for updating a position's upper tick, or false for updating a position's lower tick 是否是价格区间高位
    /// @param maxLiquidity The maximum liquidity allocation for a single tick 单个tick最大流动性
    /// @return flipped Whether the tick was flipped from initialized to uninitialized, or vice versa 状态是否翻转
    function update(
        mapping(int24 => Tick.Info) storage self,
        int24 tick,
        int24 tickCurrent,
        int128 liquidityDelta,
        uint256 feeGrowthGlobal0X128,
        uint256 feeGrowthGlobal1X128,
        uint160 secondsPerLiquidityCumulativeX128,
        int56 tickCumulative,
        uint32 time,
        bool upper,
        uint128 maxLiquidity
    ) internal returns (bool flipped) {
        Tick.Info storage info = self[tick];

        uint128 liquidityGrossBefore = info.liquidityGross;
        uint128 liquidityGrossAfter = LiquidityMath.addDelta(liquidityGrossBefore, liquidityDelta);

        require(liquidityGrossAfter <= maxLiquidity, 'LO');

        flipped = (liquidityGrossAfter == 0) != (liquidityGrossBefore == 0);

        if (liquidityGrossBefore == 0) {
            // by convention, we assume that all growth before a tick was initialized happened _below_ the tick
            // 初始化tick时，默认认为所有在tick初始化之前的增长都发生在tick的下方
            if (tick <= tickCurrent) {
                info.feeGrowthOutside0X128 = feeGrowthGlobal0X128;
                info.feeGrowthOutside1X128 = feeGrowthGlobal1X128;
                info.secondsPerLiquidityOutsideX128 = secondsPerLiquidityCumulativeX128;
                info.tickCumulativeOutside = tickCumulative;
                info.secondsOutside = time; //区块的时间戳
            }
            info.initialized = true;
        }

        info.liquidityGross = liquidityGrossAfter;

        // when the lower (upper) tick is crossed left to right (right to left), liquidity must be added (removed)
        // 价格升高（tick从左向右移动），跨过价格区间低位时，流动性增加，跨过价格区间高位时，流动性减少
        // 价格降低（tick从右向左移动），跨过价格区间低位时，流动性减少，跨过价格区间高位时，流动性增加
        info.liquidityNet = upper
            ? int256(info.liquidityNet).sub(liquidityDelta).toInt128()
            : int256(info.liquidityNet).add(liquidityDelta).toInt128();
    }

    /// @notice Clears tick data
    /// @param self The mapping containing all initialized tick information for initialized ticks
    /// @param tick The tick that will be cleared
    function clear(mapping(int24 => Tick.Info) storage self, int24 tick) internal {
        delete self[tick];
    }

    /// @notice Transitions to next tick as needed by price movement
    /// @notice 价格移动时，跨过某个tick时，该tick的数据需要更新
    /// @param self The mapping containing all tick information for initialized ticks
    /// @param tick The destination tick of the transition 被跨过的tick
    /// @param feeGrowthGlobal0X128 The all-time global fee growth, per unit of liquidity, in token0
    /// @param feeGrowthGlobal1X128 The all-time global fee growth, per unit of liquidity, in token1
    /// @param secondsPerLiquidityCumulativeX128 The current seconds per liquidity
    /// @param tickCumulative The tick * time elapsed since the pool was first initialized
    /// @param time The current block.timestamp
    /// @return liquidityNet The amount of liquidity added (subtracted) when tick is crossed from left to right (right to left)
    function cross(
        mapping(int24 => Tick.Info) storage self,
        int24 tick,
        uint256 feeGrowthGlobal0X128,
        uint256 feeGrowthGlobal1X128,
        uint160 secondsPerLiquidityCumulativeX128,
        int56 tickCumulative,
        uint32 time
    ) internal returns (int128 liquidityNet) {
        Tick.Info storage info = self[tick];
        info.feeGrowthOutside0X128 = feeGrowthGlobal0X128 - info.feeGrowthOutside0X128;
        info.feeGrowthOutside1X128 = feeGrowthGlobal1X128 - info.feeGrowthOutside1X128;
        info.secondsPerLiquidityOutsideX128 = secondsPerLiquidityCumulativeX128 - info.secondsPerLiquidityOutsideX128;
        info.tickCumulativeOutside = tickCumulative - info.tickCumulativeOutside;
        info.secondsOutside = time - info.secondsOutside;
        liquidityNet = info.liquidityNet;
    }
}
