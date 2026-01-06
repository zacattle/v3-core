// SPDX-License-Identifier: BUSL-1.1
pragma solidity >=0.5.0 <0.8.0;

import './FullMath.sol';
import './FixedPoint128.sol';
import './LiquidityMath.sol';

/// @title Position 头寸 表示一个用户在指定的价格区间内的流动性数据，还包含费用信息
/// @notice Positions represent an owner address' liquidity between a lower and upper tick boundary
/// @dev Positions store additional state for tracking fees owed to the position
library Position {
    // info stored for each user's position 头寸信息(每个提供流动性的用户拥有一个头寸)
    struct Info {
        // the amount of liquidity owned by this position 价格区间（头寸）的流动性
        uint128 liquidity;
        // fee growth per unit of liquidity as of the last update to liquidity or fees owed
        // 自上次更新流动性或应得费用时，每单位流动性的费用增长
        uint256 feeGrowthInside0LastX128;
        uint256 feeGrowthInside1LastX128;
        // the fees owed to the position owner in token0/token1
        // 该头寸用户应得的费用
        uint128 tokensOwed0;
        uint128 tokensOwed1;
    }

    /// @notice Returns the Info struct of a position, given an owner and position boundaries
    /// @notice 得到头寸的机构化数据，也就是唯一标识key(通过给定的参数)
    /// @param self The mapping containing all user positions 信息存储map
    /// @param owner The address of the position owner 流动性提供者（头寸拥有人）
    /// @param tickLower The lower tick boundary of the position 价格区间低位tick
    /// @param tickUpper The upper tick boundary of the position 价格区间高位tick
    /// @return position The position info struct of the given owners' position 头寸的机构化数据，也就是唯一标识key
    function get(
        mapping(bytes32 => Info) storage self,
        address owner,
        int24 tickLower,
        int24 tickUpper
    ) internal view returns (Position.Info storage position) {
        position = self[keccak256(abi.encodePacked(owner, tickLower, tickUpper))];
    }

    /// @notice Credits accumulated fees to a user's position 将累积费用记入用户的头寸信息
    /// @param self The individual position to update 待更新的头寸信息
    /// @param liquidityDelta The change in pool liquidity as a result of the position update 头寸更新导致的池流动性变化（有正负值）
    /// @param feeGrowthInside0X128 The all-time fee growth in token0, per unit of liquidity, inside the position's tick boundaries
    /// @param feeGrowthInside0X128
    /// @param feeGrowthInside1X128 The all-time fee growth in token1, per unit of liquidity, inside the position's tick boundaries
    /// @param feeGrowthInside1X128
    function update(
        Info storage self,
        int128 liquidityDelta,
        uint256 feeGrowthInside0X128,
        uint256 feeGrowthInside1X128
    ) internal {
        Info memory _self = self;

        uint128 liquidityNext;
        if (liquidityDelta == 0) {
            require(_self.liquidity > 0, 'NP'); // disallow pokes for 0 liquidity positions
            liquidityNext = _self.liquidity;
        } else {
            liquidityNext = LiquidityMath.addDelta(_self.liquidity, liquidityDelta);
        }

        // calculate accumulated fees 计算累计的费用
        uint128 tokensOwed0 = uint128(
            //
            FullMath.mulDiv(feeGrowthInside0X128 - _self.feeGrowthInside0LastX128, _self.liquidity, FixedPoint128.Q128)
        );
        uint128 tokensOwed1 = uint128(
            FullMath.mulDiv(feeGrowthInside1X128 - _self.feeGrowthInside1LastX128, _self.liquidity, FixedPoint128.Q128)
        );

        // update the position
        if (liquidityDelta != 0) self.liquidity = liquidityNext;
        self.feeGrowthInside0LastX128 = feeGrowthInside0X128;
        self.feeGrowthInside1LastX128 = feeGrowthInside1X128;
        if (tokensOwed0 > 0 || tokensOwed1 > 0) {
            // overflow is acceptable, have to withdraw before you hit type(uint128).max fees
            self.tokensOwed0 += tokensOwed0;
            self.tokensOwed1 += tokensOwed1;
        }
    }
}
