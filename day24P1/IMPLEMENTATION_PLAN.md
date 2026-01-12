# Deflationary Rebase Token Implementation Plan

## Overview

Implement a deflationary ERC20 token that uses a **rebase mechanism** to reduce the total supply by 1% annually. The key insight is that we store **internal shares** instead of actual balances, and use a **rebase multiplier** to calculate displayed balances.

## Rebase Algorithm Logic

### Core Concept: Shares vs Balances

In a rebase token, we distinguish between:
- **Shares (内部份额)**: The internal, immutable representation of a user's ownership
- **Balances (显示余额)**: The externally visible balance after applying the deflation multiplier

```
displayedBalance = (shares × currentMultiplier) / INITIAL_MULTIPLIER
```

### Deflation Mechanism

- **Initial State**: `multiplier = 1e18` (using 18 decimals for precision)
- **After Year 1**: `multiplier = 0.99e18` (99% of previous)
- **After Year N**: `multiplier = 0.99^N × 1e18`

When `rebase()` is called:
```
newMultiplier = currentMultiplier × 99 / 100
```

### Example Calculation

| Year | Multiplier (×10^18) | User Shares | Displayed Balance |
|------|---------------------|-------------|-------------------|
| 0    | 1.0                 | 1,000,000   | 1,000,000         |
| 1    | 0.99                | 1,000,000   | 990,000           |
| 2    | 0.9801              | 1,000,000   | 980,100           |
| 3    | 0.970299            | 1,000,000   | 970,299           |

---

## Proposed Changes

### Project Structure

```
day24/day24P1/
├── foundry.toml
├── README.md
├── src/
│   └── DeflationaryToken.sol
├── test/
│   └── DeflationaryToken.t.sol
└── lib/
    └── openzeppelin-contracts/
```

---

### Core Contract

#### [NEW] [DeflationaryToken.sol](file:///Users/wangrenchang/Desktop/ETHChingMai/day24/day24P1/src/DeflationaryToken.sol)

Key state variables:
```solidity
uint256 private constant INITIAL_MULTIPLIER = 1e18;
uint256 public multiplier = INITIAL_MULTIPLIER;
uint256 public deployTime;
uint256 public lastRebaseYear;

mapping(address => uint256) private _shares; // Internal shares
uint256 private _totalShares;
```

Key functions:
- `constructor()`: Mint initial 100M tokens as shares
- `rebase()`: Apply 1% deflation if a year has passed
- `balanceOf(address)`: Return `shares × multiplier / INITIAL_MULTIPLIER`
- `totalSupply()`: Return `totalShares × multiplier / INITIAL_MULTIPLIER`
- `transfer/transferFrom`: Transfer shares, not balances

---

### Test File

#### [NEW] [DeflationaryToken.t.sol](file:///Users/wangrenchang/Desktop/ETHChingMai/day24/day24P1/test/DeflationaryToken.t.sol)

Test cases:
1. **Initial State**: Total supply = 100M, owner balance = 100M
2. **Single Rebase**: After 1 year, balances decrease by 1%
3. **Multiple Rebases**: After N years, balances = original × 0.99^N
4. **Transfer After Rebase**: Transfers work correctly with deflated amounts
5. **Rebase Timing**: Cannot rebase before a year passes

---

## Configuration

#### [NEW] [foundry.toml](file:///Users/wangrenchang/Desktop/ETHChingMai/day24/day24P1/foundry.toml)

```toml
[profile.default]
src = "src"
out = "out"
libs = ["lib"]
remappings = [
    "@openzeppelin/contracts/=lib/openzeppelin-contracts/contracts/"
]
```

---

## Verification Plan

### Automated Tests

Run all tests with Foundry:
```bash
cd day24/day24P1
forge test -vvv
```

Expected test output:
- All tests pass
- Balances correctly reflect 1% annual deflation
- Transfer amounts are calculated correctly after rebase

### Manual Verification

1. Review test output for correct balance calculations
2. Verify rebase timing logic (year-based)
3. Confirm mathematical precision with 18 decimal places
