// SPDX-License-Identifier: GPL-2.0-or-later
pragma solidity >=0.5.0;

/// @title Pool state that never changes 池状态（不会改变）
/// @notice These parameters are fixed for a pool forever, i.e., the methods will always return the same values
interface IUniswapV3PoolImmutables {
    /// @notice The contract that deployed the pool, which must adhere to the IUniswapV3Factory interface
    /// @notice 部署池的合约，该合约必须符合IUniswapV3Factory接口，工厂合约
    /// @return The contract address 合约地址
    function factory() external view returns (address);

    /// @notice The first of the two tokens of the pool, sorted by address
    /// @notice 池中第一种代币的地址
    /// @return The token contract address
    function token0() external view returns (address);

    /// @notice The second of the two tokens of the pool, sorted by address
    /// @notice 地中第二种代币的地址，根据地址排序之后
    /// @return The token contract address
    function token1() external view returns (address);

    /// @notice The pool's fee in hundredths of a bip, i.e. 1e-6
    /// @notice 以基点的百分比形式表示的池费用，比如：1e-6，1 基点 = 0.01% = 0.0001
    /// @return The fee
    function fee() external view returns (uint24);

    /// @notice The pool tick spacing
    /// @notice tick间隔
    /// @dev Ticks can only be used at multiples of this value, minimum of 1 and always positive
    /// e.g.: a tickSpacing of 3 means ticks can be initialized every 3rd tick, i.e., ..., -6, -3, 0, 3, 6, ...
    /// This value is an int24 to avoid casting even though it is always positive.
    /// @return The tick spacing
    function tickSpacing() external view returns (int24);

    /// @notice The maximum amount of position liquidity that can use any tick in the range
    /// @notice 价格区间内任何tick位置的流动性最大值
    /// @dev This parameter is enforced per tick to prevent liquidity from overflowing a uint128 at any point, and
    /// also prevents out-of-range liquidity from being used to prevent adding in-range liquidity to a pool
    /// @return The max amount of liquidity per tick
    function maxLiquidityPerTick() external view returns (uint128);
}
