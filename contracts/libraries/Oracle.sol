// SPDX-License-Identifier: BUSL-1.1
pragma solidity >=0.5.0 <0.8.0;

/// @title Oracle 预言机，提供对各种系统设计有用的价格和流动性数据
/// @notice Provides price and liquidity data useful for a wide variety of system designs
/// @dev Instances of stored oracle data, "observations", are collected in the oracle array
/// Every pool is initialized with an oracle array length of 1. Anyone can pay the SSTOREs to increase the
/// maximum length of the oracle array. New slots will be added when the array is fully populated.
/// Observations are overwritten when the full length of the oracle array is populated.
/// The most recent observation is available, independent of the length of the oracle array, by passing 0 to observe()
library Oracle {
    struct Observation {
        // the block timestamp of the observation 观察点时间
        uint32 blockTimestamp;
        // the tick accumulator, i.e. tick * time elapsed since the pool was first initialized
        // 时间加权tick累计值，类比于（tickCumulative：行驶里程，tick: 时速 blockTimestamp： 时间点 通过这三个数可以计算平均时速）用于计算平均价格
        int56 tickCumulative;
        // the seconds per liquidity, i.e. seconds elapsed / max(1, liquidity) since the pool was first initialized
        // 时间加权流动性比率，可用于分析流动性效率，= 时间段/流动性 也就是每流动性需要的秒数
        uint160 secondsPerLiquidityCumulativeX128;
        // whether or not the observation is initialized 是否已初始化
        bool initialized;
    }

    /// @notice Transforms a previous observation into a new observation, given the passage of time and the current tick and liquidity values
    /// @notice 将上一个的观察点转换为新的观察点，给定时间戳（已向后移动）当前tick和流动性值
    /// @dev blockTimestamp _must_ be chronologically equal to or greater than last.blockTimestamp, safe for 0 or 1 overflows
    /// @param last The specified observation to be transformed 要转换的观察点
    /// @param blockTimestamp The timestamp of the new observation 时间戳
    /// @param tick The active tick at the time of the new observation 当前tick
    /// @param liquidity The total in-range liquidity at the time of the new observation 流动性值
    /// @return Observation The newly populated observation 新的观察点
    function transform(
        Observation memory last,
        uint32 blockTimestamp,
        int24 tick,
        uint128 liquidity
    ) private pure returns (Observation memory) {
        //间隔时间（秒）
        uint32 delta = blockTimestamp - last.blockTimestamp;
        return
            Observation({
                blockTimestamp: blockTimestamp,
                tickCumulative: last.tickCumulative + int56(tick) * delta, //时间加权tick累计值
                secondsPerLiquidityCumulativeX128: last.secondsPerLiquidityCumulativeX128 +
                    ((uint160(delta) << 128) / (liquidity > 0 ? liquidity : 1)), //每单位流动性需要的秒数，数值越大表示单位流动性需要的时间越长，说明流动性相对不足
                initialized: true
            });
    }

    /// @notice Initialize the oracle array by writing the first slot. Called once for the lifecycle of the observations array
    /// @notice 初始化观察点数组，只会调用一次
    /// @param self The stored oracle array
    /// @param time The time of the oracle initialization, via block.timestamp truncated to uint32
    /// @return cardinality The number of populated elements in the oracle array 观察点数组中已填充元素的数量
    /// @return cardinalityNext The new length of the oracle array, independent of population 观察点数组新长度
    function initialize(
        Observation[65535] storage self,
        uint32 time
    ) internal returns (uint16 cardinality, uint16 cardinalityNext) {
        self[0] = Observation({
            blockTimestamp: time,
            tickCumulative: 0,
            secondsPerLiquidityCumulativeX128: 0,
            initialized: true
        });
        return (1, 1);
    }

    /// @notice Writes an oracle observation to the array 写入指定位置的新的观察点
    /// @notice 写入指定位置的新的观察点，每个区块最多写入一次，Index表示最近写入的观察点索引，基数和索引必须在外部跟踪
    /// @dev Writable at most once per block. Index represents the most recently written element. cardinality and index must be tracked externally.
    /// If the index is at the end of the allowable array length (according to cardinality), and the next cardinality
    /// is greater than the current one, cardinality may be increased. This restriction is created to preserve ordering.
    /// @param self The stored oracle array 观察点数组
    /// @param index The index of the observation that was most recently written to the observations array，
    /// @param index 当前最新观察点的物理存储位置，即循环数组中存储最新观察点的实际槽位
    /// @param blockTimestamp The timestamp of the new observation -区块的时间戳
    /// @param tick The active tick at the time of the new observation -新观察点的tick
    /// @param liquidity The total in-range liquidity at the time of the new observation 流动性
    /// @param cardinality The number of populated elements in the oracle array -观察点的数量
    /// @param cardinalityNext The new length of the oracle array, independent of population -新的观察点数量
    /// @return indexUpdated The new index of the most recently written element in the oracle array  -最新写入的观察点索引
    /// @return cardinalityUpdated The new cardinality of the oracle array -观察点的数量
    function write(
        Observation[65535] storage self,
        uint16 index,
        uint32 blockTimestamp,
        int24 tick,
        uint128 liquidity,
        uint16 cardinality,
        uint16 cardinalityNext
    ) internal returns (uint16 indexUpdated, uint16 cardinalityUpdated) {
        Observation memory last = self[index];

        // early return if we've already written an observation this block
        // 如果已经写入了该块的观察点，则直接返回
        if (last.blockTimestamp == blockTimestamp) return (index, cardinality);

        // if the conditions are right, we can bump the cardinality 扩容+1
        if (cardinalityNext > cardinality && index == (cardinality - 1)) {
            cardinalityUpdated = cardinalityNext;
        } else {
            cardinalityUpdated = cardinality;
        }
        //实现固定大小数组的循环写入，索引在 [0, cardinalityUpdated-1] 范围内循环
        indexUpdated = (index + 1) % cardinalityUpdated;
        self[indexUpdated] = transform(last, blockTimestamp, tick, liquidity);
    }

    /// @notice Prepares the oracle array to store up to `next` observations
    /// @notice 当合约需要增加预言机观察点历史记录的容量时，调用此函数进行预扩容，以确保后续的观察点写入操作更加高效，避免在交易过程中产生额外的 gas 成本。
    /// @param self The stored oracle array 观察点数组
    /// @param current The current next cardinality of the oracle array
    /// @param next The proposed next cardinality which will be populated in the oracle array
    /// @return next The next cardinality which will be populated in the oracle array
    function grow(Observation[65535] storage self, uint16 current, uint16 next) internal returns (uint16) {
        require(current > 0, 'I');
        // no-op if the passed next value isn't greater than the current next value
        if (next <= current) return current;
        // store in each slot to prevent fresh SSTOREs in swaps
        // this data will not be used because the initialized boolean is still false
        for (uint16 i = current; i < next; i++) self[i].blockTimestamp = 1;
        return next;
    }

    /// @notice comparator for 32-bit timestamps
    /// @notice 32-bit截断时间戳比较，a和b是严格在时间顺序上 <= time,a和b都是截断后的值，需要在截断前做好比较，
    /// uint32 time, uint32 a, uint32 都存在溢出的可能
    /// @dev safe for 0 or 1 overflows, a and b _must_ be chronologically before or equal to time
    /// @param time A timestamp truncated to 32 bits
    /// @param a A comparison timestamp from which to determine the relative position of `time`
    /// @param b From which to determine the relative position of `time`
    /// @return bool Whether `a` is chronologically <= `b`
    function lte(uint32 time, uint32 a, uint32 b) private pure returns (bool) {
        // if there hasn't been overflow, no need to adjust
        if (a <= time && b <= time) return a <= b;

        uint256 aAdjusted = a > time ? a : a + 2 ** 32;
        uint256 bAdjusted = b > time ? b : b + 2 ** 32;

        return aAdjusted <= bAdjusted;
    }

    /// @notice Fetches the observations beforeOrAt and atOrAfter a target, i.e. where [beforeOrAt, atOrAfter] is satisfied.
    /// @notice 二分查找法查找指定时间戳附近的两个观察点
    /// The result may be the same observation, or adjacent observations.
    /// @dev The answer must be contained in the array, used when the target is located within the stored observation
    /// boundaries: older than the most recent observation and younger, or the same age as, the oldest observation
    /// @param self The stored oracle array 观察点数组
    /// @param time The current block.timestamp 当前区块时间戳
    /// @param target The timestamp at which the reserved observation should be for 查询的时间戳
    /// @param index The index of the observation that was most recently written to the observations array
    /// @param index 当前最新观察点的物理存储位置，即循环数组中存储最新观察点的实际槽位 范围 [0, cardinality-1]
    /// @param cardinality The number of populated elements in the oracle array 实际已初始化的观察点数量
    /// @return beforeOrAt The observation recorded before, or at, the target
    /// @return atOrAfter The observation recorded at, or after, the target
    function binarySearch(
        Observation[65535] storage self,
        uint32 time,
        uint32 target,
        uint16 index,
        uint16 cardinality
    ) private view returns (Observation memory beforeOrAt, Observation memory atOrAfter) {
        /**
          index表示最近写入的观察点，由于是循环写入，index的下一个一定是最早写入的观察点
          二分查找法首次查找需要一个最早写入的观察点和一个最后写入的观察点
          由于是循环写入，最后写入的观察点真实的index可能会小于最早写入的观察点，在二分查找法中，不合理，此处是把循环数组拉直成一个index值线性增长的数组
          得到 l 表示拉直后数组的起点，得到 r 表示拉直后数组的终点 来进行二分查找
         */
        uint256 l = (index + 1) % cardinality; // oldest observation
        uint256 r = l + cardinality - 1; // newest observation
        uint256 i;
        while (true) {
            i = (l + r) / 2;

            beforeOrAt = self[i % cardinality];

            // we've landed on an uninitialized tick, keep searching higher (more recently)
            if (!beforeOrAt.initialized) {
                l = i + 1;
                continue;
            }

            atOrAfter = self[(i + 1) % cardinality];

            bool targetAtOrAfter = lte(time, beforeOrAt.blockTimestamp, target);

            // check if we've found the answer!
            if (targetAtOrAfter && lte(time, target, atOrAfter.blockTimestamp)) break;

            if (!targetAtOrAfter) r = i - 1;
            else l = i + 1;
        }
    }

    /// @notice Fetches the observations beforeOrAt and atOrAfter a given target, i.e. where [beforeOrAt, atOrAfter] is satisfied
    /// @notice 得到指定时间戳的前后观察点
    /// @dev Assumes there is at least 1 initialized observation.
    /// Used by observeSingle() to compute the counterfactual accumulator values as of a given block timestamp.
    /// @param self The stored oracle array 观察点数组
    /// @param time The current block.timestamp 当前区块的时间戳
    /// @param target The timestamp at which the reserved observation should be for 搜索的时间戳
    /// @param tick The active tick at the time of the returned or simulated observation 当前tick
    /// @param index The index of the observation that was most recently written to the observations array 当前最新观察点的物理存储位置，即循环数组中存储最新观察点的实际槽位 范围 [0, cardinality-1]
    /// @param liquidity The total pool liquidity at the time of the call 流动性
    /// @param cardinality The number of populated elements in the oracle array 数组基础
    /// @return beforeOrAt The observation which occurred at, or before, the given timestamp 小于等于给定时间戳的观察点
    /// @return atOrAfter The observation which occurred at, or after, the given timestamp   大于等于给定时间戳的观察点
    function getSurroundingObservations(
        Observation[65535] storage self,
        uint32 time,
        uint32 target,
        int24 tick,
        uint16 index,
        uint128 liquidity,
        uint16 cardinality
    ) private view returns (Observation memory beforeOrAt, Observation memory atOrAfter) {
        // optimistically set before to the newest observation 乐观假设观察点在最新的观察点之前
        beforeOrAt = self[index];

        // if the target is chronologically at or after the newest observation, we can early return
        // 如果给定的时间戳小于等于最新的观察点，则直接返回
        if (lte(time, beforeOrAt.blockTimestamp, target)) {
            if (beforeOrAt.blockTimestamp == target) {
                // if newest observation equals target, we're in the same block, so we can ignore atOrAfter
                return (beforeOrAt, atOrAfter);
            } else {
                // otherwise, we need to transform
                return (beforeOrAt, transform(beforeOrAt, target, tick, liquidity));
            }
        }

        // now, set before to the oldest observation 得到最早写入的观察点
        beforeOrAt = self[(index + 1) % cardinality];
        // 此时，cardinality > 实际已写入的观察点数量时，循环数组的最后一个元素还没有被写入
        if (!beforeOrAt.initialized) beforeOrAt = self[0];

        // ensure that the target is chronologically at or after the oldest observation
        // 校验搜索的时间戳一定要在最早写入的观察点之后
        require(lte(time, beforeOrAt.blockTimestamp, target), 'OLD');

        // if we've reached this point, we have to binary search
        return binarySearch(self, time, target, index, cardinality);
    }

    /// @dev Reverts if an observation at or before the desired observation timestamp does not exist.
    //  用于获取指定时间之前（那个时间戳）的累积值观测数据，如果secondsAgo = 0 表示返回当前的累积值观测数据
    /// 0 may be passed as `secondsAgo' to return the current cumulative values.
    /// If called with a timestamp falling between two observations, returns the counterfactual accumulator values
    /// at exactly the timestamp between the two observations.
    /// @param self The stored oracle array
    /// @param time The current block timestamp 当前区块的时间戳
    /// @param secondsAgo The amount of time to look back, in seconds, at which point to return an observation
    /// @param tick The current tick 当前tick
    /// @param index The index of the observation that was most recently written to the observations array
    /// @param liquidity The current in-range pool liquidity
    /// @param cardinality The number of populated elements in the oracle array
    /// @return tickCumulative The tick * time elapsed since the pool was first initialized, as of `secondsAgo`  tick 的时间加权累积值
    /// @return secondsPerLiquidityCumulativeX128 The time elapsed / max(1, liquidity) since the pool was first initialized, as of `secondsAgo`
    /// 流动性的倒数的时间加权累积值
    function observeSingle(
        Observation[65535] storage self,
        uint32 time,
        uint32 secondsAgo,
        int24 tick,
        uint16 index,
        uint128 liquidity,
        uint16 cardinality
    ) internal view returns (int56 tickCumulative, uint160 secondsPerLiquidityCumulativeX128) {
        // secondsAgo == 0 表示最新的观察点 因为time表示当前区块的时间戳
        if (secondsAgo == 0) {
            Observation memory last = self[index];
            //表示最新区块的观察点还没有写入
            if (last.blockTimestamp != time) last = transform(last, time, tick, liquidity);
            return (last.tickCumulative, last.secondsPerLiquidityCumulativeX128);
        }

        uint32 target = time - secondsAgo;

        (Observation memory beforeOrAt, Observation memory atOrAfter) = getSurroundingObservations(
            self,
            time,
            target,
            tick,
            index,
            liquidity,
            cardinality
        );

        if (target == beforeOrAt.blockTimestamp) {
            // we're at the left boundary
            return (beforeOrAt.tickCumulative, beforeOrAt.secondsPerLiquidityCumulativeX128);
        } else if (target == atOrAfter.blockTimestamp) {
            // we're at the right boundary
            return (atOrAfter.tickCumulative, atOrAfter.secondsPerLiquidityCumulativeX128);
        } else {
            // we're in the middle 中间位置 需要计算得到
            uint32 observationTimeDelta = atOrAfter.blockTimestamp - beforeOrAt.blockTimestamp;
            uint32 targetDelta = target - beforeOrAt.blockTimestamp;
            return (
                beforeOrAt.tickCumulative +
                    ((atOrAfter.tickCumulative - beforeOrAt.tickCumulative) / observationTimeDelta) *
                    targetDelta,
                beforeOrAt.secondsPerLiquidityCumulativeX128 +
                    uint160(
                        (uint256(
                            atOrAfter.secondsPerLiquidityCumulativeX128 - beforeOrAt.secondsPerLiquidityCumulativeX128
                        ) * targetDelta) / observationTimeDelta
                    )
            );
        }
    }

    /// @notice Returns the accumulator values as of each time seconds ago from the given time in the array of `secondsAgos`
    /// @notice 用于获取多个指定时间之前（那个时间戳）的累积值观测数据，如果secondsAgo = 0 表示返回当前的累积值观测数据
    /// @dev Reverts if `secondsAgos` > oldest observation
    /// @param self The stored oracle array
    /// @param time The current block.timestamp
    /// @param secondsAgos Each amount of time to look back, in seconds, at which point to return an observation
    /// @param tick The current tick
    /// @param index The index of the observation that was most recently written to the observations array
    /// @param liquidity The current in-range pool liquidity
    /// @param cardinality The number of populated elements in the oracle array
    /// @return tickCumulatives The tick * time elapsed since the pool was first initialized, as of each `secondsAgo`
    /// @return secondsPerLiquidityCumulativeX128s The cumulative seconds / max(1, liquidity) since the pool was first initialized, as of each `secondsAgo`
    function observe(
        Observation[65535] storage self,
        uint32 time,
        uint32[] memory secondsAgos,
        int24 tick,
        uint16 index,
        uint128 liquidity,
        uint16 cardinality
    ) internal view returns (int56[] memory tickCumulatives, uint160[] memory secondsPerLiquidityCumulativeX128s) {
        require(cardinality > 0, 'I');

        tickCumulatives = new int56[](secondsAgos.length);
        secondsPerLiquidityCumulativeX128s = new uint160[](secondsAgos.length);
        for (uint256 i = 0; i < secondsAgos.length; i++) {
            (tickCumulatives[i], secondsPerLiquidityCumulativeX128s[i]) = observeSingle(
                self,
                time,
                secondsAgos[i],
                tick,
                index,
                liquidity,
                cardinality
            );
        }
    }
}
