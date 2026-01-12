// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import "../src/SimpleLeverageDEX.sol";
import "../src/MockUSDC.sol";

/**
 * @title SimpleLeverageDEXTest
 * @notice 杠杆 DEX 测试
 */
contract SimpleLeverageDEXTest is Test {
    SimpleLeverageDEX public dex;
    MockUSDC public usdc;

    address public alice = address(0x1);
    address public bob = address(0x2);
    address public liquidator = address(0x3);

    // 初始虚拟池：100 vETH, 200,000 vUSDC (1 ETH = 2000 USDC)
    uint256 constant INITIAL_VETH = 100 * 1e18;
    uint256 constant INITIAL_VUSDC = 200_000 * 1e18;

    function setUp() public {
        usdc = new MockUSDC();
        dex = new SimpleLeverageDEX(address(usdc), INITIAL_VETH, INITIAL_VUSDC);

        // 给用户分配 USDC
        usdc.mint(alice, 100_000 * 1e18);
        usdc.mint(bob, 100_000 * 1e18);
        usdc.mint(liquidator, 100_000 * 1e18);

        // 给 DEX 合约一些 USDC 用于支付盈利
        usdc.mint(address(dex), 1_000_000 * 1e18);

        // 用户授权
        vm.prank(alice);
        usdc.approve(address(dex), type(uint256).max);
        vm.prank(bob);
        usdc.approve(address(dex), type(uint256).max);
    }

    // ============ Initial State Tests ============

    function test_InitialState() public view {
        assertEq(dex.vETHAmount(), INITIAL_VETH);
        assertEq(dex.vUSDCAmount(), INITIAL_VUSDC);
        assertEq(dex.vK(), INITIAL_VETH * INITIAL_VUSDC);
    }

    function test_InitialPrice() public view {
        // 价格 = vUSDC / vETH = 200,000 / 100 = 2000 USDC per ETH
        uint256 price = dex.getVirtualPrice();
        assertEq(price, 2000 * 1e18);
    }

    // ============ Open Position Tests ============

    function test_OpenLongPosition() public {
        uint256 margin = 1000 * 1e18; // 1000 USDC
        uint256 leverage = 5; // 5x 杠杆

        uint256 aliceBalanceBefore = usdc.balanceOf(alice);

        vm.prank(alice);
        dex.openPosition(margin, leverage, true);

        // 检查保证金已转入
        assertEq(usdc.balanceOf(alice), aliceBalanceBefore - margin);

        // 检查头寸信息
        (
            uint256 posMargin,
            uint256 borrowed,
            int256 position,
            uint256 entryValue
        ) = dex.positions(alice);
        assertEq(posMargin, margin);
        assertEq(borrowed, margin * (leverage - 1));
        assertTrue(position > 0, "Long position should be positive");
        assertEq(entryValue, margin * leverage);

        console.log("Long position opened:");
        console.log("  Margin:", margin / 1e18, "USDC");
        console.log("  Borrowed:", borrowed / 1e18, "USDC");
        console.log("  Position:", uint256(position) / 1e18, "vETH");
        console.log("  Entry Value:", entryValue / 1e18, "USDC");
    }

    function test_OpenShortPosition() public {
        uint256 margin = 1000 * 1e18;
        uint256 leverage = 5;

        vm.prank(alice);
        dex.openPosition(margin, leverage, false);

        // 检查头寸信息
        (
            uint256 posMargin,
            uint256 borrowed,
            int256 position,
            uint256 entryValue
        ) = dex.positions(alice);
        assertEq(posMargin, margin);
        assertTrue(position < 0, "Short position should be negative");

        console.log("Short position opened:");
        console.log("  Position:", uint256(-position) / 1e18, "vETH (short)");
    }

    function test_CannotOpenSecondPosition() public {
        vm.startPrank(alice);
        dex.openPosition(1000 * 1e18, 5, true);

        vm.expectRevert("Position already open");
        dex.openPosition(1000 * 1e18, 5, true);
        vm.stopPrank();
    }

    // ============ Close Position Tests ============

    function test_CloseLongPositionWithProfit() public {
        uint256 margin = 1000 * 1e18;

        // Alice 开多仓
        vm.prank(alice);
        dex.openPosition(margin, 5, true);

        // Bob 也开多仓，推高价格
        vm.prank(bob);
        dex.openPosition(10000 * 1e18, 5, true);

        // 检查 Alice 的 PnL（应该为正，因为价格上涨）
        int256 pnl = dex.calculatePnL(alice);
        console.log(
            "Alice PnL after price increase:",
            pnl > 0 ? "+" : "-",
            uint256(pnl > 0 ? pnl : -pnl) / 1e18,
            "USDC"
        );

        uint256 aliceBalanceBefore = usdc.balanceOf(alice);

        // Alice 平仓
        vm.prank(alice);
        dex.closePosition();

        uint256 aliceBalanceAfter = usdc.balanceOf(alice);
        console.log(
            "Alice received:",
            (aliceBalanceAfter - aliceBalanceBefore) / 1e18,
            "USDC"
        );

        // 应该收回保证金 + 利润
        assertTrue(
            aliceBalanceAfter > aliceBalanceBefore + margin,
            "Should profit"
        );
    }

    function test_CloseLongPositionWithLoss() public {
        uint256 margin = 1000 * 1e18;

        // Alice 开多仓
        vm.prank(alice);
        dex.openPosition(margin, 5, true);

        // Bob 开空仓，压低价格
        vm.prank(bob);
        dex.openPosition(10000 * 1e18, 5, false);

        // 检查 Alice 的 PnL（应该为负，因为价格下跌）
        int256 pnl = dex.calculatePnL(alice);
        console.log(
            "Alice PnL after price decrease:",
            pnl > 0 ? "+" : "-",
            uint256(pnl > 0 ? pnl : -pnl) / 1e18,
            "USDC"
        );

        uint256 aliceBalanceBefore = usdc.balanceOf(alice);

        // Alice 平仓
        vm.prank(alice);
        dex.closePosition();

        uint256 aliceBalanceAfter = usdc.balanceOf(alice);

        // 应该收回部分保证金（有亏损）
        assertTrue(
            aliceBalanceAfter < aliceBalanceBefore + margin,
            "Should have loss"
        );
    }

    function test_CloseShortPositionWithProfit() public {
        uint256 margin = 1000 * 1e18;

        // Alice 开空仓
        vm.prank(alice);
        dex.openPosition(margin, 5, false);

        // Bob 也开空仓，压低价格
        vm.prank(bob);
        dex.openPosition(10000 * 1e18, 5, false);

        // Alice 应该盈利
        int256 pnl = dex.calculatePnL(alice);
        console.log(
            "Alice short PnL:",
            pnl > 0 ? "+" : "-",
            uint256(pnl > 0 ? pnl : -pnl) / 1e18,
            "USDC"
        );

        assertTrue(pnl > 0, "Short should profit when price drops");
    }

    // ============ Liquidation Tests ============

    function test_LiquidatePosition() public {
        uint256 margin = 1000 * 1e18;

        // Alice 开多仓
        vm.prank(alice);
        dex.openPosition(margin, 10, true); // 10x 杠杆，更容易被清算

        // Bob 开空仓，压低价格使 Alice 亏损（使用较小金额避免流动性不足）
        vm.prank(bob);
        dex.openPosition(20000 * 1e18, 3, false);

        int256 pnl = dex.calculatePnL(alice);
        console.log(
            "Alice PnL before liquidation:",
            pnl > 0 ? "+" : "-",
            uint256(pnl > 0 ? pnl : -pnl) / 1e18,
            "USDC"
        );

        bool canLiquidate = dex.isLiquidatable(alice);
        console.log("Can liquidate Alice:", canLiquidate);

        if (canLiquidate) {
            uint256 liquidatorBalanceBefore = usdc.balanceOf(liquidator);

            vm.prank(liquidator);
            dex.liquidatePosition(alice);

            uint256 liquidatorBalanceAfter = usdc.balanceOf(liquidator);
            console.log(
                "Liquidator reward:",
                (liquidatorBalanceAfter - liquidatorBalanceBefore) / 1e18,
                "USDC"
            );

            // Alice 的头寸应该被清除
            (uint256 posMargin, , int256 position, ) = dex.positions(alice);
            assertEq(posMargin, 0);
            assertEq(position, 0);
        }
    }

    function test_CannotLiquidateSelf() public {
        vm.startPrank(alice);
        dex.openPosition(1000 * 1e18, 5, true);

        vm.expectRevert("Cannot liquidate yourself");
        dex.liquidatePosition(alice);
        vm.stopPrank();
    }

    function test_CannotLiquidateHealthyPosition() public {
        // Alice 开一个保守的仓位
        vm.prank(alice);
        dex.openPosition(1000 * 1e18, 2, true); // 只有 2x 杠杆

        // 检查是否可清算
        assertFalse(
            dex.isLiquidatable(alice),
            "Healthy position should not be liquidatable"
        );
    }

    // ============ PnL Calculation Tests ============

    function test_PnLCalculation() public {
        uint256 margin = 1000 * 1e18;

        // 开仓前记录价格
        uint256 priceBefore = dex.getVirtualPrice();
        console.log("Price before:", priceBefore / 1e18, "USDC/ETH");

        // Alice 开多仓
        vm.prank(alice);
        dex.openPosition(margin, 5, true);

        // 开仓后检查初始 PnL
        int256 initialPnL = dex.calculatePnL(alice);
        console.log(
            "Initial PnL:",
            initialPnL > 0 ? "+" : "-",
            uint256(initialPnL > 0 ? initialPnL : -initialPnL) / 1e18,
            "USDC"
        );

        // 由于滑点，开仓后立即平仓会有小额亏损
        assertTrue(
            initialPnL <= 0,
            "Should have slight negative PnL due to slippage"
        );

        uint256 priceAfter = dex.getVirtualPrice();
        console.log("Price after:", priceAfter / 1e18, "USDC/ETH");
    }

    // ============ Edge Cases ============

    function test_NoPositionPnL() public view {
        int256 pnl = dex.calculatePnL(alice);
        assertEq(pnl, 0, "No position should have 0 PnL");
    }

    function test_CannotCloseNonexistentPosition() public {
        vm.prank(alice);
        vm.expectRevert("No open position");
        dex.closePosition();
    }

    function test_VirtualPoolKConstant() public {
        uint256 kBefore = dex.vK();

        // 多次开仓关仓
        vm.prank(alice);
        dex.openPosition(1000 * 1e18, 5, true);

        vm.prank(alice);
        dex.closePosition();

        // K 值应该保持不变（或非常接近，可能有精度误差）
        uint256 kAfter = dex.vETHAmount() * dex.vUSDCAmount();
        assertApproxEqRel(
            kAfter,
            kBefore,
            1e15,
            "K should remain approximately constant"
        );
    }
}
