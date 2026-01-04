// SPDX-License-Identifier: GPL-2.0-or-later
pragma solidity >=0.5.0;

/// @title 无权限限制的池操作
/// @notice Contains pool methods that can be called by anyone
interface IUniswapV3PoolActions {
    /// @notice Sets the initial price for the pool
    /// @notice 初始化，设置池的初始价格
    /// @dev Price is represented as a sqrt(amountToken1/amountToken0) Q64.96 value
    /// @param sqrtPriceX96 the initial sqrt price of the pool as a Q64.96 价格的开平方数值（Q64.96格式）
    function initialize(uint160 sqrtPriceX96) external;

    /// @notice Adds liquidity for the given recipient/tickLower/tickUpper position
    /// @notice 添加流动性（添加用户头寸position） 该方法的调用者会收到一个IUniswapV3MintCallback#uniswapV3MintCallback回调，要求其必须完成指定token0 或 token1金额
    ///         的支付汇入，具体的金额依赖价格区间，流动性金额和当前价格
    /// @dev The caller of this method receives a callback in the form of IUniswapV3MintCallback#uniswapV3MintCallback
    /// in which they must pay any token0 or token1 owed for the liquidity. The amount of token0/token1 due depends
    /// on tickLower, tickUpper, the amount of liquidity, and the current price.
    /// @param recipient The address for which the liquidity will be created 流动性添加人
    /// @param tickLower The lower tick of the position in which to add liquidity 价格区间低位
    /// @param tickUpper The upper tick of the position in which to add liquidity 价格区间高位
    /// @param amount The amount of liquidity to mint 流动性金额
    /// @param data Any data that should be passed through to the callback 其他参数 会传递给回调函数
    /// @return amount0 The amount of token0 that was paid to mint the given amount of liquidity. Matches the value in the callback 需要支付token0的金额
    /// @return amount1 The amount of token1 that was paid to mint the given amount of liquidity. Matches the value in the callback 需要支付token1的金额
    function mint(
        address recipient,
        int24 tickLower,
        int24 tickUpper,
        uint128 amount,
        bytes calldata data
    ) external returns (uint256 amount0, uint256 amount1);

    /// @notice Collects tokens owed to a position
    /// @notice 提现用户头寸中的费用（包括手续费）
    /// @dev Does not recompute fees earned, which must be done either via mint or burn of any amount of liquidity.
    /// Collect must be called by the position owner. To withdraw only token0 or only token1, amount0Requested or
    /// amount1Requested may be set to zero. To withdraw all tokens owed, caller may pass any value greater than the
    /// actual tokens owed, e.g. type(uint128).max. Tokens owed may be from accumulated swap fees or burned liquidity.
    /// @param recipient The address which should receive the fees collected 代币接收地址
    /// @param tickLower The lower tick of the position for which to collect fees 用户提现的价格区间低位
    /// @param tickUpper The upper tick of the position for which to collect fees 用户提现的价格区间高位
    /// @param amount0Requested How much token0 should be withdrawn from the fees owed 提现的代币token0数量
    /// @param amount1Requested How much token1 should be withdrawn from the fees owed 提现的代币token1数量
    /// @return amount0 The amount of fees collected in token0 最终提现的代币token0数量
    /// @return amount1 The amount of fees collected in token1 最终提现的代币token1数量
    function collect(
        address recipient,
        int24 tickLower,
        int24 tickUpper,
        uint128 amount0Requested,
        uint128 amount1Requested
    ) external returns (uint128 amount0, uint128 amount1);

    /// @notice Burn liquidity from the sender and account tokens owed for the liquidity to the position
    /// @notice 减少流动性，会触发归属用户头寸的费用计算（amount != 0 时），但是手续费的提现通过#collect方法
    /// @dev Can be used to trigger a recalculation of fees owed to a position by calling with an amount of 0
    /// @dev Fees must be collected separately via a call to #collect
    /// @param tickLower The lower tick of the position for which to burn liquidity 用户头寸的价格区间低位
    /// @param tickUpper The upper tick of the position for which to burn liquidity 用户头寸的价格区间高位
    /// @param amount How much liquidity to burn 减少的流动性数量
    /// @return amount0 The amount of token0 sent to the recipient 返回用户的代币token0数量
    /// @return amount1 The amount of token1 sent to the recipient 返回用户的代币token1数量
    function burn(int24 tickLower, int24 tickUpper, uint128 amount) external returns (uint256 amount0, uint256 amount1);

    /// @notice Swap token0 for token1, or token1 for token0
    /// @notice 交换 token0 到 token1, 或者 token1 到 token0，该方法的调用者会收到一个IUniswapV3MintCallback#uniswapV3SwapCallback回调
    /// @dev The caller of this method receives a callback in the form of IUniswapV3SwapCallback#uniswapV3SwapCallback
    /// @param recipient The address to receive the output of the swap 交换得到的代币接收地址
    /// @param zeroForOne The direction of the swap, true for token0 to token1, false for token1 to token0 ---> true表示交换 token0 到 token1，反之token1 到 token0
    /// @param amountSpecified The amount of the swap, which implicitly configures the swap as exact input (positive), or exact output (negative)
    ///                         交换的代币金额，可为正负值，正值：表示指定注入的代币金额由系统计算兑换后的另一种代币金额 负值：表示指定得到的代币金额由系统计算需要注入的另一种代币金额
    /// @param sqrtPriceLimitX96 The Q64.96 sqrt price limit. If zero for one, the price cannot be less than this
    /// value after the swap. If one for zero, the price cannot be greater than this value after the swap
    /// @param sqrtPriceLimitX96 价格限制，zeroForOne = true,用token0兑换token1时（导致价格下降），此时sqrtPriceLimitX96表示价格不能低于这个值，反之依然
    /// @param data Any data to be passed through to the callback 其他数据 会传递给回调函数
    /// @return amount0 The delta of the balance of token0 of the pool, exact when negative, minimum when positive
    ///                 正值：表示用户需要注入最小代币数量 负值:表示用户会得到的代币金额
    /// @return amount1 The delta of the balance of token1 of the pool, exact when negative, minimum when positive
    function swap(
        address recipient,
        bool zeroForOne,
        int256 amountSpecified,
        uint160 sqrtPriceLimitX96,
        bytes calldata data
    ) external returns (int256 amount0, int256 amount1);

    /// @notice Receive token0 and/or token1 and pay it back, plus a fee, in the callback
    /// @notice 借出token0和/或token1，并在回调中支付利息后返还
    /// @dev The caller of this method receives a callback in the form of IUniswapV3FlashCallback#uniswapV3FlashCallback
    /// @dev Can be used to donate underlying tokens pro-rata to currently in-range liquidity providers by calling
    /// with 0 amount{0,1} and sending the donation amount(s) from the callback
    /// @param recipient The address which will receive the token0 and token1 amounts ---> 接收token0和token1的地址
    /// @param amount0 The amount of token0 to send 想要借出的token0的金额
    /// @param amount1 The amount of token1 to send 想要借出的token1的金额
    /// @param data Any data to be passed through to the callback 其他数据
    function flash(address recipient, uint256 amount0, uint256 amount1, bytes calldata data) external;

    /// @notice Increase the maximum number of price and liquidity observations that this pool will store
    /// @notice 增加此池将存储的价格和流动性观察点的最大数量
    /// @dev This method is no-op if the pool already has an observationCardinalityNext greater than or equal to
    /// the input observationCardinalityNext.
    /// @param observationCardinalityNext The desired minimum number of observations for the pool to store 期望的观察点数量
    function increaseObservationCardinalityNext(uint16 observationCardinalityNext) external;
}
