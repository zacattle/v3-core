// SPDX-License-Identifier: GPL-2.0-or-later
pragma solidity >=0.5.0;

/// @title Callback for IUniswapV3PoolActions#mint 添加流动性后调用
/// @notice Any contract that calls IUniswapV3PoolActions#mint must implement this interface
interface IUniswapV3MintCallback {
    /// @notice Called to `msg.sender` after minting liquidity to a position from IUniswapV3Pool#mint.
    //                 回调 `msg.sender` 在IUniswapV3Pool#mint中添加流动性后调用
    /// @dev In the implementation you must pay the pool tokens owed for the minted liquidity.
    /// The caller of this method must be checked to be a UniswapV3Pool deployed by the canonical UniswapV3Factory.
    /// @param amount0Owed The amount of token0 due to the pool for the minted liquidity 提供流动性池需要的token0的数量
    /// @param amount1Owed The amount of token1 due to the pool for the minted liquidity 提供流动性池需要的token1的数量
    /// @param data Any data passed through by the caller via the IUniswapV3PoolActions#mint call 其他参数
    function uniswapV3MintCallback(uint256 amount0Owed, uint256 amount1Owed, bytes calldata data) external;
}
