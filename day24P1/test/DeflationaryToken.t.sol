// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import "../src/DeflationaryToken.sol";

/**
 * @title DeflationaryTokenTest
 * @notice 通缩型 Rebase Token 测试
 */
contract DeflationaryTokenTest is Test {
    DeflationaryToken public token;

    address public owner = address(this);
    address public alice = address(0x1);
    address public bob = address(0x2);

    uint256 constant INITIAL_SUPPLY = 100_000_000 * 1e18;
    uint256 constant ONE_YEAR = 365 days;

    function setUp() public {
        token = new DeflationaryToken("Deflationary Token", "DEFL");
    }

    // ============ Initial State Tests ============

    function test_InitialSupply() public view {
        assertEq(
            token.totalSupply(),
            INITIAL_SUPPLY,
            "Initial supply should be 100M"
        );
    }

    function test_InitialBalance() public view {
        assertEq(
            token.balanceOf(owner),
            INITIAL_SUPPLY,
            "Owner should have all tokens"
        );
    }

    function test_InitialMultiplier() public view {
        assertEq(token.multiplier(), 1e18, "Initial multiplier should be 1e18");
    }

    function test_InitialYear() public view {
        assertEq(token.getCurrentYear(), 0, "Initial year should be 0");
        assertEq(token.lastRebaseYear(), 0, "Last rebase year should be 0");
    }

    function test_TokenMetadata() public view {
        assertEq(token.name(), "Deflationary Token");
        assertEq(token.symbol(), "DEFL");
        assertEq(token.decimals(), 18);
    }

    // ============ Rebase Tests ============

    function test_CannotRebaseBeforeOneYear() public {
        // 尝试在一年之前 rebase，应该失败
        vm.expectRevert("DeflationaryToken: cannot rebase yet");
        token.rebase();
    }

    function test_RebaseAfterOneYear() public {
        // 快进一年
        vm.warp(block.timestamp + ONE_YEAR);

        // 执行 rebase
        token.rebase();

        // 验证乘数减少了 1%
        uint256 expectedMultiplier = (1e18 * 99) / 100;
        assertEq(
            token.multiplier(),
            expectedMultiplier,
            "Multiplier should be 99% of original"
        );

        // 验证总供应量减少了 1%
        uint256 expectedSupply = (INITIAL_SUPPLY * 99) / 100;
        assertEq(
            token.totalSupply(),
            expectedSupply,
            "Total supply should decrease by 1%"
        );

        // 验证用户余额减少了 1%
        assertEq(
            token.balanceOf(owner),
            expectedSupply,
            "Owner balance should decrease by 1%"
        );
    }

    function test_RebaseAfterTwoYears() public {
        // 快进两年
        vm.warp(block.timestamp + 2 * ONE_YEAR);

        // 执行 rebase（会补齐两次）
        token.rebase();

        // 验证乘数：99% × 99% = 98.01%
        uint256 expectedMultiplier = (1e18 * 99 * 99) / (100 * 100);
        assertEq(
            token.multiplier(),
            expectedMultiplier,
            "Multiplier should be 99%^2 of original"
        );

        // 验证总供应量：100M × 99%^2 = 98,010,000
        uint256 expectedSupply = (INITIAL_SUPPLY * 99 * 99) / (100 * 100);
        assertEq(
            token.totalSupply(),
            expectedSupply,
            "Total supply should decrease by ~2%"
        );
    }

    function test_MultipleRebases() public {
        uint256 supply = INITIAL_SUPPLY;

        // 模拟 5 年的 rebase
        for (uint256 i = 1; i <= 5; i++) {
            vm.warp(block.timestamp + ONE_YEAR);
            token.rebase();

            // 验证每年减少 1%
            supply = (supply * 99) / 100;
            assertEq(
                token.totalSupply(),
                supply,
                string.concat("Supply after year ", vm.toString(i))
            );
        }

        // 5 年后的供应量：100M × 0.99^5 ≈ 95,099,005
        console.log("Supply after 5 years:", token.totalSupply());
    }

    function test_CannotRebaseTwiceInSameYear() public {
        // 快进一年
        vm.warp(block.timestamp + ONE_YEAR);

        // 第一次 rebase 成功
        token.rebase();

        // 同一年内第二次 rebase 应该失败
        vm.expectRevert("DeflationaryToken: cannot rebase yet");
        token.rebase();
    }

    // ============ Transfer Tests ============

    function test_TransferBeforeRebase() public {
        uint256 transferAmount = 1_000_000 * 1e18; // 100万

        token.transfer(alice, transferAmount);

        assertEq(
            token.balanceOf(alice),
            transferAmount,
            "Alice should receive correct amount"
        );
        assertEq(
            token.balanceOf(owner),
            INITIAL_SUPPLY - transferAmount,
            "Owner balance should decrease"
        );
    }

    function test_TransferAfterRebase() public {
        uint256 transferAmount = 1_000_000 * 1e18; // 100万

        // 先转一些给 Alice
        token.transfer(alice, transferAmount);
        uint256 aliceInitialBalance = token.balanceOf(alice);

        // 快进一年并 rebase
        vm.warp(block.timestamp + ONE_YEAR);
        token.rebase();

        // 验证 Alice 余额也减少了 1%
        uint256 expectedAliceBalance = (aliceInitialBalance * 99) / 100;
        assertEq(
            token.balanceOf(alice),
            expectedAliceBalance,
            "Alice balance should decrease by 1%"
        );

        // 计算 Alice 的新余额后进行转账
        uint256 aliceNewBalance = token.balanceOf(alice);
        uint256 newTransferAmount = aliceNewBalance / 2;

        vm.prank(alice);
        token.transfer(bob, newTransferAmount);

        assertEq(
            token.balanceOf(bob),
            newTransferAmount,
            "Bob should receive correct amount"
        );
    }

    function test_BalanceConsistencyAfterRebase() public {
        // 分发代币给多个用户
        uint256 aliceAmount = 10_000_000 * 1e18;
        uint256 bobAmount = 20_000_000 * 1e18;

        token.transfer(alice, aliceAmount);
        token.transfer(bob, bobAmount);

        uint256 ownerAmount = INITIAL_SUPPLY - aliceAmount - bobAmount;

        // 验证初始总和
        assertEq(
            token.balanceOf(owner) +
                token.balanceOf(alice) +
                token.balanceOf(bob),
            INITIAL_SUPPLY,
            "Initial balances should sum to total supply"
        );

        // 快进一年并 rebase
        vm.warp(block.timestamp + ONE_YEAR);
        token.rebase();

        // 验证 rebase 后总和仍然等于新的总供应量
        uint256 newTotalSupply = token.totalSupply();
        assertEq(
            token.balanceOf(owner) +
                token.balanceOf(alice) +
                token.balanceOf(bob),
            newTotalSupply,
            "Balances should sum to new total supply after rebase"
        );

        // 验证比例保持不变
        // Owner: 70%, Alice: 10%, Bob: 20%
        assertApproxEqRel(
            token.balanceOf(owner),
            (newTotalSupply * 70) / 100,
            1e15,
            "Owner ratio preserved"
        );
        assertApproxEqRel(
            token.balanceOf(alice),
            (newTotalSupply * 10) / 100,
            1e15,
            "Alice ratio preserved"
        );
        assertApproxEqRel(
            token.balanceOf(bob),
            (newTotalSupply * 20) / 100,
            1e15,
            "Bob ratio preserved"
        );
    }

    // ============ Shares Tests ============

    function test_SharesRemainConstant() public {
        uint256 transferAmount = 1_000_000 * 1e18;
        token.transfer(alice, transferAmount);

        uint256 aliceSharesBefore = token.sharesOf(alice);

        // Rebase 后 shares 应该不变
        vm.warp(block.timestamp + ONE_YEAR);
        token.rebase();

        uint256 aliceSharesAfter = token.sharesOf(alice);
        assertEq(
            aliceSharesBefore,
            aliceSharesAfter,
            "Shares should remain constant after rebase"
        );
    }

    function test_TotalSharesConstant() public {
        uint256 totalSharesBefore = token.totalShares();

        // Rebase 后 totalShares 应该不变
        vm.warp(block.timestamp + ONE_YEAR);
        token.rebase();

        uint256 totalSharesAfter = token.totalShares();
        assertEq(
            totalSharesBefore,
            totalSharesAfter,
            "Total shares should remain constant"
        );
    }

    // ============ Approval Tests ============

    function test_ApproveAndTransferFrom() public {
        uint256 transferAmount = 1_000_000 * 1e18;

        // Owner 授权 Alice
        token.approve(alice, transferAmount);
        assertEq(token.allowance(owner, alice), transferAmount);

        // Alice 代 Owner 转账给 Bob
        vm.prank(alice);
        token.transferFrom(owner, bob, transferAmount);

        assertEq(token.balanceOf(bob), transferAmount);
    }

    // ============ Edge Cases ============

    function test_LongTermDeflation() public {
        // 模拟 50 年的通缩
        for (uint256 i = 0; i < 50; i++) {
            vm.warp(block.timestamp + ONE_YEAR);
            token.rebase();
        }

        // 50 年后供应量：100M × 0.99^50 ≈ 60.5M
        uint256 finalSupply = token.totalSupply();
        console.log("Supply after 50 years:", finalSupply);

        // 验证供应量大于 60M 小于 61M
        assertTrue(finalSupply > 60_000_000 * 1e18, "Should be > 60M");
        assertTrue(finalSupply < 61_000_000 * 1e18, "Should be < 61M");
    }

    function test_RebaseEvent() public {
        vm.warp(block.timestamp + ONE_YEAR);

        // 验证 Rebase 事件被正确触发
        vm.expectEmit(true, false, false, true);
        emit DeflationaryToken.Rebase(
            1,
            (1e18 * 99) / 100,
            (INITIAL_SUPPLY * 99) / 100
        );

        token.rebase();
    }
}
