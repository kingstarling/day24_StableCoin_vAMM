# Day 24 P1: 通缩型 Rebase Token

## 项目概述

这是一个实现通缩型 Rebase Token (ERC20) 的项目，用于理解 Rebase 型代币的实现原理。
https://decert.me/challenge/2d4df0b6-17dc-4e5b-8f3a-728ed855e292
### 特性

- **初始发行量**: 1 亿 (100,000,000) 代币
- **通缩机制**: 每过一年，总供应量在上一年基础上减少 1%
- **自动余额调整**: `balanceOf()` 方法反映通缩后的正确余额
- **Rebase 触发**: 调用 `rebase()` 方法进行通缩

---

## Rebase 算法详解

### 核心概念：Shares（份额）vs Balances（余额）

传统的 ERC20 代币直接存储用户的余额。而 Rebase Token 的关键创新在于：

> **内部存储的是 Shares（份额），而非 Balance（余额）**

```
显示余额 = (份额 × 当前乘数) / 初始乘数
```

### 为什么使用 Shares？

想象一下，如果有 100 万用户持有代币，每年需要 rebase 时：

- ❌ **传统方式**: 需要遍历并更新每个用户的余额 → Gas 成本极高，几乎不可行
- ✅ **Shares 方式**: 只需更新一个全局乘数 → 一次操作即可

### 算法流程

```
┌─────────────────────────────────────────────────────────────┐
│                    Rebase 算法流程                          │
├─────────────────────────────────────────────────────────────┤
│                                                             │
│  1. 初始状态                                                │
│     - multiplier = 1e18 (100%)                             │
│     - 用户 A 份额 = 1,000,000                              │
│     - 用户 A 余额 = 1,000,000 × 1e18 / 1e18 = 1,000,000   │
│                                                             │
│  2. 第一年后调用 rebase()                                   │
│     - multiplier = 1e18 × 99 / 100 = 0.99e18              │
│     - 用户 A 份额 = 1,000,000 (不变!)                      │
│     - 用户 A 余额 = 1,000,000 × 0.99e18 / 1e18 = 990,000  │
│                                                             │
│  3. 第二年后调用 rebase()                                   │
│     - multiplier = 0.99e18 × 99 / 100 = 0.9801e18         │
│     - 用户 A 份额 = 1,000,000 (仍然不变!)                  │
│     - 用户 A 余额 = 1,000,000 × 0.9801e18 / 1e18 = 980,100│
│                                                             │
└─────────────────────────────────────────────────────────────┘
```

### 数学公式

#### 1. 乘数更新公式

```
新乘数 = 当前乘数 × 99 / 100
```

N 年后的乘数：
```
multiplier_N = 1e18 × (0.99)^N
```

#### 2. 余额计算公式

```solidity
function balanceOf(address account) public view returns (uint256) {
    return (shares[account] * multiplier) / INITIAL_MULTIPLIER;
}
```

#### 3. 份额与余额转换

```solidity
// 余额 → 份额（用于转账时计算需要转移多少份额）
shares = (balance * INITIAL_MULTIPLIER) / multiplier

// 份额 → 余额（用于显示用户余额）
balance = (shares * multiplier) / INITIAL_MULTIPLIER
```

### 示例计算表

| 年份 | 乘数 (×10^18) | 用户份额 | 显示余额 | 减少百分比 |
|------|---------------|----------|----------|------------|
| 0    | 1.0000        | 1,000,000| 1,000,000| 0%         |
| 1    | 0.9900        | 1,000,000| 990,000  | 1%         |
| 2    | 0.9801        | 1,000,000| 980,100  | ~2%        |
| 3    | 0.9703        | 1,000,000| 970,299  | ~3%        |
| 5    | 0.9510        | 1,000,000| 951,009  | ~5%        |
| 10   | 0.9044        | 1,000,000| 904,382  | ~10%       |
| 50   | 0.6050        | 1,000,000| 605,006  | ~40%       |

---

## 合约接口

### 核心方法

```solidity
// 执行 rebase 通缩
function rebase() external returns (bool);

// 查询余额（反映通缩后的数量）
function balanceOf(address account) public view returns (uint256);

// 查询总供应量（反映通缩后的数量）
function totalSupply() public view returns (uint256);

// 查询用户的原始份额
function sharesOf(address account) public view returns (uint256);

// 查询当前乘数
function multiplier() public view returns (uint256);
```

### 状态变量

| 变量名 | 类型 | 说明 |
|--------|------|------|
| `multiplier` | uint256 | 当前乘数，初始为 1e18 |
| `deployTime` | uint256 | 合约部署时间戳 |
| `lastRebaseYear` | uint256 | 上次 rebase 的年份 |

---

## 快速开始

### 环境要求

- [Foundry](https://getfoundry.sh/)

### 安装

```bash
cd day24/day24P1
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

### 测试覆盖

项目包含 18 个测试用例，覆盖以下场景：

1. **初始状态测试**
   - 初始供应量为 1 亿
   - 初始乘数为 1e18
   
2. **Rebase 功能测试**
   - 一年后正确减少 1%
   - 多年累计通缩
   - 无法在同一年内重复 rebase
   
3. **转账测试**
   - rebase 前后转账正确性
   - 余额一致性验证
   
4. **边界测试**
   - 50 年长期通缩模拟

---

## 测试输出示例

```
Ran 18 tests for test/DeflationaryToken.t.sol:DeflationaryTokenTest
[PASS] test_ApproveAndTransferFrom() (gas: 62946)
[PASS] test_BalanceConsistencyAfterRebase() (gas: 140384)
[PASS] test_CannotRebaseBeforeOneYear() (gas: 13645)
[PASS] test_MultipleRebases() (gas: 94125)
Logs:
  Supply after 5 years: 95099004990000000000000000

[PASS] test_LongTermDeflation() (gas: 356367)
Logs:
  Supply after 50 years: 60500606713753663500000000

Suite result: ok. 18 passed; 0 failed; 0 skipped
```

---

## 项目结构

```
day24/day24P1/
├── foundry.toml           # Foundry 配置
├── README.md              # 项目文档
├── src/
│   └── DeflationaryToken.sol   # 主合约
├── test/
│   └── DeflationaryToken.t.sol # 测试文件
└── lib/
    ├── forge-std/
    └── openzeppelin-contracts/
```

---

## 关键设计决策

### 1. 为什么用 `multiplier` 而非 `divisor`？

使用乘数可以避免除法精度损失，且更直观地表示"当前价值是原始价值的多少百分比"。

### 2. 为什么支持补齐多年？

如果错过了 rebase 窗口，合约会在下次调用时补齐所有缺失的年份，确保通缩效果正确。

### 3. 精度处理

使用 `1e18` 作为精度基准（与 ETH 相同的 18 位小数），确保计算精度足够。

---

## 扩展阅读

- [Ampleforth Protocol](https://www.ampleforth.org/) - 弹性供应货币
- [Rebasing Tokens Explained](https://academy.binance.com/en/articles/elastic-supply-tokens-explained)
- [OpenZeppelin ERC20](https://docs.openzeppelin.com/contracts/4.x/erc20)
