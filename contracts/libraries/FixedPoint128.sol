// SPDX-License-Identifier: GPL-2.0-or-later
pragma solidity >=0.4.0;

/// @title FixedPoint128 Q128格式数值的操作常量
/// @notice A library for handling binary fixed point numbers, see https://en.wikipedia.org/wiki/Q_(number_format)
library FixedPoint128 {
    // 2^{128}的十六进制表示形式
    uint256 internal constant Q128 = 0x100000000000000000000000000000000;
}
