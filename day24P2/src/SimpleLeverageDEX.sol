// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";

/**
 * @title SimpleLeverageDEX
 * @notice 基于 vAMM 机制的极简杠杆 DEX
 * @dev 使用虚拟 AMM 池来计算杠杆头寸的价格
 *
 * vAMM 原理：
 * 1. 维护一个虚拟的 ETH/USDC 池，遵循恒定乘积公式：vETHAmount * vUSDCAmount = vK
 * 2. 开多仓：用 USDC 在虚拟池中"购买" vETH，池中 vUSDC 增加，vETH 减少
 * 3. 开空仓：在虚拟池中"卖出" vETH 换取 vUSDC，池中 vETH 增加，vUSDC 减少
 * 4. 平仓时反向操作，根据当前池价格计算盈亏
 */
contract SimpleLeverageDEX {
    // ============ Constants ============

    /// @notice 清算阈值：亏损超过保证金的 80% 时可被清算
    uint256 public constant LIQUIDATION_THRESHOLD = 80;

    // ============ State Variables ============

    /// @notice 虚拟池常数 K = vETHAmount * vUSDCAmount
    uint256 public vK;

    /// @notice 虚拟池中的 ETH 数量
    uint256 public vETHAmount;

    /// @notice 虚拟池中的 USDC 数量
    uint256 public vUSDCAmount;

    /// @notice USDC 代币合约
    IERC20 public USDC;

    /// @notice 用户头寸信息
    struct PositionInfo {
        uint256 margin; // 保证金（真实的 USDC）
        uint256 borrowed; // 借入的资金（杠杆部分）
        int256 position; // 虚拟 ETH 持仓（正数为多仓，负数为空仓）
        uint256 entryValue; // 开仓时的仓位价值（用于计算 PnL）
    }

    /// @notice 用户地址 => 头寸信息
    mapping(address => PositionInfo) public positions;

    // ============ Events ============

    event PositionOpened(
        address indexed user,
        uint256 margin,
        uint256 leverage,
        bool long,
        int256 position,
        uint256 entryValue
    );

    event PositionClosed(address indexed user, int256 pnl, uint256 payout);

    event PositionLiquidated(
        address indexed user,
        address indexed liquidator,
        int256 pnl,
        uint256 liquidatorReward
    );

    // ============ Constructor ============

    /**
     * @notice 构造函数
     * @param _usdc USDC 代币地址
     * @param vEth 虚拟池初始 ETH 数量
     * @param vUSDC 虚拟池初始 USDC 数量
     */
    constructor(address _usdc, uint256 vEth, uint256 vUSDC) {
        USDC = IERC20(_usdc);
        vETHAmount = vEth;
        vUSDCAmount = vUSDC;
        vK = vEth * vUSDC;
    }

    // ============ Core Functions ============

    /**
     * @notice 开启杠杆头寸
     * @param _margin 保证金数量（USDC）
     * @param level 杠杆倍数
     * @param long true 为做多，false 为做空
     *
     * vAMM 计算逻辑：
     * - 做多：用 leveragedAmount 的 USDC "购买" vETH
     *   新 vUSDC = 旧 vUSDC + leveragedAmount
     *   新 vETH = vK / 新 vUSDC
     *   获得的 vETH = 旧 vETH - 新 vETH
     *
     * - 做空：用 leveragedAmount 计算需要"卖出"多少 vETH
     *   新 vUSDC = 旧 vUSDC - leveragedAmount
     *   新 vETH = vK / 新 vUSDC
     *   卖出的 vETH = 新 vETH - 旧 vETH（记录为负数）
     */
    function openPosition(uint256 _margin, uint256 level, bool long) external {
        require(positions[msg.sender].position == 0, "Position already open");
        require(_margin > 0, "Margin must be greater than 0");
        require(level > 0 && level <= 10, "Invalid leverage level");

        // 转入保证金
        USDC.transferFrom(msg.sender, address(this), _margin);

        // 计算杠杆金额
        uint256 leveragedAmount = _margin * level;
        uint256 borrowAmount = leveragedAmount - _margin;

        PositionInfo storage pos = positions[msg.sender];
        pos.margin = _margin;
        pos.borrowed = borrowAmount;

        if (long) {
            // 做多：用 USDC 购买 vETH
            // 新 vUSDC = vUSDCAmount + leveragedAmount
            uint256 newVUSDCAmount = vUSDCAmount + leveragedAmount;
            // 新 vETH = vK / 新 vUSDC
            uint256 newVETHAmount = vK / newVUSDCAmount;
            // 获得的 vETH 数量
            uint256 ethBought = vETHAmount - newVETHAmount;

            // 更新虚拟池状态
            vUSDCAmount = newVUSDCAmount;
            vETHAmount = newVETHAmount;

            // 记录多仓（正数）
            pos.position = int256(ethBought);
            // 记录开仓价值（用于计算 PnL）
            pos.entryValue = leveragedAmount;
        } else {
            // 做空：卖出 vETH 获得 USDC
            // 新 vUSDC = vUSDCAmount - leveragedAmount
            require(vUSDCAmount > leveragedAmount, "Insufficient liquidity");
            uint256 newVUSDCAmount = vUSDCAmount - leveragedAmount;
            // 新 vETH = vK / 新 vUSDC
            uint256 newVETHAmount = vK / newVUSDCAmount;
            // 需要"卖出"的 vETH 数量
            uint256 ethSold = newVETHAmount - vETHAmount;

            // 更新虚拟池状态
            vUSDCAmount = newVUSDCAmount;
            vETHAmount = newVETHAmount;

            // 记录空仓（负数）
            pos.position = -int256(ethSold);
            // 记录开仓价值
            pos.entryValue = leveragedAmount;
        }

        emit PositionOpened(
            msg.sender,
            _margin,
            level,
            long,
            pos.position,
            pos.entryValue
        );
    }

    /**
     * @notice 关闭头寸并结算
     * @dev 不考虑协议亏损，即使亏损超过保证金也只损失保证金
     *
     * 平仓逻辑：
     * - 多仓（position > 0）：将 vETH 卖回池中换取 USDC
     *   新 vETH = 旧 vETH + position
     *   新 vUSDC = vK / 新 vETH
     *   获得的 USDC = 旧 vUSDC - 新 vUSDC
     *
     * - 空仓（position < 0）：买回 vETH 归还
     *   新 vETH = 旧 vETH + position（position 为负数，所以是减少）
     *   新 vUSDC = vK / 新 vETH
     *   需要支付的 USDC = 新 vUSDC - 旧 vUSDC
     */
    function closePosition() external {
        PositionInfo memory pos = positions[msg.sender];
        require(pos.position != 0, "No open position");

        // 计算当前仓位价值和 PnL
        int256 pnl = calculatePnL(msg.sender);

        // 反向操作恢复虚拟池
        if (pos.position > 0) {
            // 多仓平仓：卖出 vETH
            uint256 ethAmount = uint256(pos.position);
            uint256 newVETHAmount = vETHAmount + ethAmount;
            uint256 newVUSDCAmount = vK / newVETHAmount;

            vETHAmount = newVETHAmount;
            vUSDCAmount = newVUSDCAmount;
        } else {
            // 空仓平仓：买回 vETH
            uint256 ethAmount = uint256(-pos.position);
            uint256 newVETHAmount = vETHAmount - ethAmount;
            uint256 newVUSDCAmount = vK / newVETHAmount;

            vETHAmount = newVETHAmount;
            vUSDCAmount = newVUSDCAmount;
        }

        // 计算用户应得金额：保证金 + 盈亏
        uint256 payout;
        if (pnl >= 0) {
            payout = pos.margin + uint256(pnl);
        } else {
            uint256 loss = uint256(-pnl);
            // 亏损不能超过保证金
            payout = loss >= pos.margin ? 0 : pos.margin - loss;
        }

        // 清除头寸
        delete positions[msg.sender];

        // 转出资金给用户
        if (payout > 0) {
            USDC.transfer(msg.sender, payout);
        }

        emit PositionClosed(msg.sender, pnl, payout);
    }

    /**
     * @notice 清算头寸
     * @param _user 被清算用户地址
     * @dev 清算条件：亏损 > 保证金的 80%
     *      清算人获得剩余保证金作为奖励
     */
    function liquidatePosition(address _user) external {
        require(_user != msg.sender, "Cannot liquidate yourself");

        PositionInfo memory pos = positions[_user];
        require(pos.position != 0, "No open position");

        // 计算盈亏
        int256 pnl = calculatePnL(_user);

        // 检查是否满足清算条件：亏损 > 保证金的 80%
        require(pnl < 0, "Position is not in loss");
        uint256 loss = uint256(-pnl);
        uint256 liquidationThreshold = (pos.margin * LIQUIDATION_THRESHOLD) /
            100;
        require(loss >= liquidationThreshold, "Position not liquidatable");

        // 反向操作恢复虚拟池
        if (pos.position > 0) {
            uint256 ethAmount = uint256(pos.position);
            uint256 newVETHAmount = vETHAmount + ethAmount;
            uint256 newVUSDCAmount = vK / newVETHAmount;

            vETHAmount = newVETHAmount;
            vUSDCAmount = newVUSDCAmount;
        } else {
            uint256 ethAmount = uint256(-pos.position);
            uint256 newVETHAmount = vETHAmount - ethAmount;
            uint256 newVUSDCAmount = vK / newVETHAmount;

            vETHAmount = newVETHAmount;
            vUSDCAmount = newVUSDCAmount;
        }

        // 计算清算人奖励：剩余保证金
        uint256 liquidatorReward = loss >= pos.margin ? 0 : pos.margin - loss;

        // 清除头寸
        delete positions[_user];

        // 清算人获得奖励
        if (liquidatorReward > 0) {
            USDC.transfer(msg.sender, liquidatorReward);
        }

        emit PositionLiquidated(_user, msg.sender, pnl, liquidatorReward);
    }

    /**
     * @notice 计算用户头寸的盈亏
     * @param user 用户地址
     * @return 盈亏金额（正数为盈利，负数为亏损）
     *
     * 计算逻辑：
     * - 多仓：当前能卖出多少 USDC - 开仓时花费的 USDC
     * - 空仓：开仓时获得的 USDC - 当前需要买回的 USDC
     */
    function calculatePnL(address user) public view returns (int256) {
        PositionInfo memory pos = positions[user];
        if (pos.position == 0) {
            return 0;
        }

        uint256 currentValue;

        if (pos.position > 0) {
            // 多仓：计算当前卖出 vETH 能获得多少 USDC
            uint256 ethAmount = uint256(pos.position);
            uint256 newVETHAmount = vETHAmount + ethAmount;
            uint256 newVUSDCAmount = vK / newVETHAmount;
            // 当前仓位价值 = 能换回的 USDC
            currentValue = vUSDCAmount - newVUSDCAmount;
        } else {
            // 空仓：计算当前买回 vETH 需要多少 USDC
            uint256 ethAmount = uint256(-pos.position);
            uint256 newVETHAmount = vETHAmount - ethAmount;
            uint256 newVUSDCAmount = vK / newVETHAmount;
            // 当前需要支付的 USDC
            uint256 costToBuyBack = newVUSDCAmount - vUSDCAmount;
            // 空仓盈亏 = 开仓获得 - 平仓需要支付
            // entryValue 是开仓时获得的 USDC 数量
            // 如果 costToBuyBack < entryValue，说明盈利
            if (costToBuyBack <= pos.entryValue) {
                return int256(pos.entryValue - costToBuyBack);
            } else {
                return -int256(costToBuyBack - pos.entryValue);
            }
        }

        // 多仓盈亏 = 当前价值 - 开仓价值
        if (currentValue >= pos.entryValue) {
            return int256(currentValue - pos.entryValue);
        } else {
            return -int256(pos.entryValue - currentValue);
        }
    }

    // ============ View Functions ============

    /**
     * @notice 获取当前虚拟 ETH 价格（以 USDC 计价）
     * @return 每个 vETH 的 USDC 价格
     */
    function getVirtualPrice() external view returns (uint256) {
        return (vUSDCAmount * 1e18) / vETHAmount;
    }

    /**
     * @notice 检查头寸是否可被清算
     * @param user 用户地址
     * @return 是否可清算
     */
    function isLiquidatable(address user) external view returns (bool) {
        PositionInfo memory pos = positions[user];
        if (pos.position == 0) {
            return false;
        }

        int256 pnl = calculatePnL(user);
        if (pnl >= 0) {
            return false;
        }

        uint256 loss = uint256(-pnl);
        uint256 liquidationThreshold = (pos.margin * LIQUIDATION_THRESHOLD) /
            100;
        return loss >= liquidationThreshold;
    }
}
