# Day 24 P2: 极简杠杆 DEX (vAMM)

https://decert.me/challenge/2d4df0b6-17dc-4e5b-8f3a-728ed855e292

## 项目概述

基于 **vAMM (Virtual Automated Market Maker)** 机制实现的极简杠杆 DEX，支持开多/空仓、平仓结算和清算功能。
https://decert.me/challenge/832502d6-e09a-4e08-9d0a-22b1ac51c1be
---

## vAMM 原理

### 什么是 vAMM？

vAMM 是 Perpetual Protocol 首创的虚拟 AMM 机制：

- **虚拟池**：不持有真实资产，只维护虚拟的 ETH/USDC 数量
- **恒定乘积**：遵循 `vETH × vUSDC = K` 公式
- **价格发现**：通过虚拟池的比例确定价格

```
┌─────────────────────────────────────────────────────────────────┐
│                        vAMM 原理图                              │
├─────────────────────────────────────────────────────────────────┤
│                                                                 │
│   虚拟池：                                                      │
│   ┌───────────────────────────────────────┐                    │
│   │  vETH: 100    │    vUSDC: 200,000     │                    │
│   │               │                       │                    │
│   │     K = 100 × 200,000 = 20,000,000    │                    │
│   └───────────────────────────────────────┘                    │
│                                                                 │
│   价格 = vUSDC / vETH = 2000 USDC/ETH                          │
│                                                                 │
│   做多：添加 vUSDC → 获取 vETH                                  │
│   做空：添加 vETH → 获取 vUSDC                                  │
│                                                                 │
└─────────────────────────────────────────────────────────────────┘
```

---

## 核心功能

### 1. 开仓 `openPosition(uint256 _margin, uint level, bool long)`

| 参数 | 类型 | 说明 |
|------|------|------|
| `_margin` | uint256 | 保证金（真实 USDC） |
| `level` | uint256 | 杠杆倍数（1-10x） |
| `long` | bool | true=做多, false=做空 |

**做多逻辑：**
```solidity
// 用杠杆金额"购买" vETH
leveragedAmount = margin × level
newVUSDC = vUSDCAmount + leveragedAmount
newVETH = K / newVUSDC
ethBought = vETHAmount - newVETH  // 正数，多仓
```

**做空逻辑：**
```solidity
// "卖出" vETH 获取 USDC
newVUSDC = vUSDCAmount - leveragedAmount
newVETH = K / newVUSDC
ethSold = newVETH - vETHAmount  // 负数，空仓
```

### 2. 平仓 `closePosition()`

反向操作恢复虚拟池，计算盈亏并结算：

```
盈亏 = 当前仓位价值 - 开仓价值
用户获得 = 保证金 + 盈亏（不低于 0）
```

### 3. 清算 `liquidatePosition(address _user)`

| 条件 | 说明 |
|------|------|
| 清算阈值 | 亏损 ≥ 保证金的 80% |
| 清算人限制 | 不能清算自己 |
| 清算奖励 | 剩余保证金归清算人 |

---

## 算法详解

### PnL 计算

```solidity
// 多仓 PnL
currentValue = 卖出 vETH 能获得的 USDC
PnL = currentValue - entryValue

// 空仓 PnL  
costToBuyBack = 买回 vETH 需要的 USDC
PnL = entryValue - costToBuyBack
```

### 示例场景

假设初始池：100 vETH, 200,000 vUSDC（价格 = 2000 USDC/ETH）

**Alice 开 5x 多仓（保证金 1000 USDC）：**
```
杠杆金额 = 1000 × 5 = 5000 USDC
新 vUSDC = 200,000 + 5000 = 205,000
新 vETH = 20,000,000 / 205,000 = 97.56
获得 vETH = 100 - 97.56 = 2.44
新价格 = 205,000 / 97.56 = 2101 USDC/ETH ↑
```

**价格上涨后 Alice 平仓：**
```
卖出 2.44 vETH
新 vETH = 97.56 + 2.44 = 100
新 vUSDC = 20,000,000 / 100 = 200,000
获得 USDC = 205,000 - 200,000 = 5000
PnL = 5000 - 5000 = 0（无滑点情况）
```

---

## 快速开始

### 安装

```bash
cd day24/day24P2
forge install
```

### 编译

```bash
forge build
```

### 测试

```bash
forge test -vvv
```

---

## 测试用例

| 测试 | 说明 | 状态 |
|------|------|------|
| `test_OpenLongPosition` | 开多仓验证 | ✅ |
| `test_OpenShortPosition` | 开空仓验证 | ✅ |
| `test_CloseLongPositionWithProfit` | 多仓盈利平仓 | ✅ |
| `test_CloseLongPositionWithLoss` | 多仓亏损平仓 | ✅ |
| `test_CloseShortPositionWithProfit` | 空仓盈利平仓 | ✅ |
| `test_LiquidatePosition` | 清算功能 | ✅ |
| `test_CannotLiquidateSelf` | 禁止自我清算 | ✅ |
| `test_VirtualPoolKConstant` | K 值恒定验证 | ✅ |

---

## 项目结构

```
day24/day24P2/
├── foundry.toml
├── README.md
├── src/
│   ├── SimpleLeverageDEX.sol    # 主合约
│   └── MockUSDC.sol             # 测试用 USDC
├── test/
│   └── SimpleLeverageDEX.t.sol  # 测试文件
└── lib/
```

---

## 合约接口

```solidity
// 开仓
function openPosition(uint256 _margin, uint256 level, bool long) external;

// 平仓
function closePosition() external;

// 清算
function liquidatePosition(address _user) external;

// 计算 PnL
function calculatePnL(address user) public view returns (int256);

// 检查是否可清算
function isLiquidatable(address user) external view returns (bool);

// 获取虚拟价格
function getVirtualPrice() external view returns (uint256);
```

---

## 注意事项

1. **滑点影响**：大额交易会显著影响价格
2. **精度损失**：使用整数运算，存在精度误差
3. **简化实现**：不考虑资金费率、强平风险等复杂机制
4. **不考虑协议亏损**：用户亏损最多为保证金

---

## 扩展阅读

- [Perpetual Protocol vAMM](https://docs.perp.com/docs/concepts/vamm)
- [Uniswap Constant Product Formula](https://docs.uniswap.org/contracts/v2/concepts/protocol-overview/how-uniswap-works)
