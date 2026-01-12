// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import "@openzeppelin/contracts/access/Ownable.sol";

/**
 * @title DeflationaryToken
 * @notice 通缩型 Rebase Token - 每年减少 1% 的供应量
 * @dev 使用 shares 机制实现 rebase 功能，内部存储份额而非余额
 *
 * Rebase 算法原理：
 * 1. 用户的实际存储是 shares（份额），而非直接的 balance
 * 2. multiplier 初始为 1e18，每次 rebase 后变为原来的 99%
 * 3. 显示余额 = (shares × multiplier) / INITIAL_MULTIPLIER
 * 4. 这样所有用户的余额会同时按比例减少，无需逐个修改
 */
contract DeflationaryToken is IERC20, IERC20Metadata, Ownable {
    // ============ Constants ============

    /// @notice 初始乘数，用于精度计算 (1e18 = 100%)
    uint256 private constant INITIAL_MULTIPLIER = 1e18;

    /// @notice 每年通缩比例：99% = 100% - 1%
    uint256 private constant DEFLATION_RATE = 99;

    /// @notice 比例基数：100%
    uint256 private constant RATE_BASE = 100;

    /// @notice 一年的秒数
    uint256 private constant SECONDS_PER_YEAR = 365 days;

    /// @notice 初始发行量：1 亿 (100,000,000 with 18 decimals)
    uint256 private constant INITIAL_SUPPLY = 100_000_000 * 1e18;

    // ============ State Variables ============

    /// @notice 代币名称
    string private _name;

    /// @notice 代币符号
    string private _symbol;

    /// @notice 当前乘数，用于计算实际余额
    uint256 public multiplier;

    /// @notice 合约部署时间
    uint256 public deployTime;

    /// @notice 上次 rebase 的年份（从部署开始计算）
    uint256 public lastRebaseYear;

    /// @notice 用户的 shares（内部份额）
    mapping(address => uint256) private _shares;

    /// @notice 授权额度（以份额计）
    mapping(address => mapping(address => uint256)) private _allowances;

    /// @notice 总份额
    uint256 private _totalShares;

    // ============ Events ============

    /// @notice Rebase 事件
    /// @param year 当前年份（从部署开始）
    /// @param newMultiplier 新的乘数
    /// @param totalSupply 新的总供应量
    event Rebase(
        uint256 indexed year,
        uint256 newMultiplier,
        uint256 totalSupply
    );

    // ============ Constructor ============

    /**
     * @notice 构造函数
     * @param name_ 代币名称
     * @param symbol_ 代币符号
     */
    constructor(
        string memory name_,
        string memory symbol_
    ) Ownable(msg.sender) {
        _name = name_;
        _symbol = symbol_;

        // 初始化乘数
        multiplier = INITIAL_MULTIPLIER;

        // 记录部署时间
        deployTime = block.timestamp;

        // 初始年份为 0
        lastRebaseYear = 0;

        // 铸造初始供应量给部署者
        // 初始时 shares = balance（因为 multiplier = INITIAL_MULTIPLIER）
        _shares[msg.sender] = INITIAL_SUPPLY;
        _totalShares = INITIAL_SUPPLY;

        emit Transfer(address(0), msg.sender, INITIAL_SUPPLY);
    }

    // ============ ERC20 Metadata ============

    /// @notice 返回代币名称
    function name() public view override returns (string memory) {
        return _name;
    }

    /// @notice 返回代币符号
    function symbol() public view override returns (string memory) {
        return _symbol;
    }

    /// @notice 返回代币精度
    function decimals() public pure override returns (uint8) {
        return 18;
    }

    // ============ Core Rebase Logic ============

    /**
     * @notice 执行 rebase 操作，使供应量通缩 1%
     * @dev 只有当距离上次 rebase 超过一年时才能执行
     * @return 成功返回 true
     *
     * 算法说明：
     * 1. 计算当前年份：(当前时间 - 部署时间) / 一年秒数
     * 2. 如果当前年份 > 上次 rebase 年份，则可以 rebase
     * 3. 新乘数 = 旧乘数 × 99 / 100
     * 4. 所有用户余额自动按比例减少（因为 balanceOf 使用乘数计算）
     */
    function rebase() external returns (bool) {
        uint256 currentYear = _getCurrentYear();

        require(
            currentYear > lastRebaseYear,
            "DeflationaryToken: cannot rebase yet"
        );

        // 计算需要 rebase 的次数（支持补齐多年未 rebase 的情况）
        uint256 yearsToRebase = currentYear - lastRebaseYear;

        // 逐年应用通缩
        for (uint256 i = 0; i < yearsToRebase; i++) {
            multiplier = (multiplier * DEFLATION_RATE) / RATE_BASE;
        }

        // 更新上次 rebase 年份
        lastRebaseYear = currentYear;

        emit Rebase(currentYear, multiplier, totalSupply());

        return true;
    }

    /**
     * @notice 获取当前年份（从部署开始计算）
     * @return 当前年份，0 表示第一年
     */
    function _getCurrentYear() internal view returns (uint256) {
        return (block.timestamp - deployTime) / SECONDS_PER_YEAR;
    }

    /**
     * @notice 获取当前年份（外部可调用）
     */
    function getCurrentYear() external view returns (uint256) {
        return _getCurrentYear();
    }

    /**
     * @notice 将份额转换为余额
     * @param shares 份额数量
     * @return 对应的余额
     */
    function _sharesToBalance(uint256 shares) internal view returns (uint256) {
        return (shares * multiplier) / INITIAL_MULTIPLIER;
    }

    /**
     * @notice 将余额转换为份额
     * @param balance 余额数量
     * @return 对应的份额
     */
    function _balanceToShares(uint256 balance) internal view returns (uint256) {
        return (balance * INITIAL_MULTIPLIER) / multiplier;
    }

    // ============ ERC20 Implementation ============

    /**
     * @notice 返回总供应量（反映通缩后的数量）
     */
    function totalSupply() public view override returns (uint256) {
        return _sharesToBalance(_totalShares);
    }

    /**
     * @notice 返回用户余额（反映通缩后的数量）
     * @param account 用户地址
     */
    function balanceOf(address account) public view override returns (uint256) {
        return _sharesToBalance(_shares[account]);
    }

    /**
     * @notice 返回用户的原始份额（内部数据）
     * @param account 用户地址
     */
    function sharesOf(address account) public view returns (uint256) {
        return _shares[account];
    }

    /**
     * @notice 返回总份额（内部数据）
     */
    function totalShares() public view returns (uint256) {
        return _totalShares;
    }

    /**
     * @notice 转账
     * @param to 接收地址
     * @param amount 转账金额（显示余额）
     */
    function transfer(
        address to,
        uint256 amount
    ) public override returns (bool) {
        _transfer(msg.sender, to, amount);
        return true;
    }

    /**
     * @notice 查询授权额度
     */
    function allowance(
        address owner,
        address spender
    ) public view override returns (uint256) {
        return _allowances[owner][spender];
    }

    /**
     * @notice 授权
     */
    function approve(
        address spender,
        uint256 amount
    ) public override returns (bool) {
        _approve(msg.sender, spender, amount);
        return true;
    }

    /**
     * @notice 授权转账
     */
    function transferFrom(
        address from,
        address to,
        uint256 amount
    ) public override returns (bool) {
        _spendAllowance(from, msg.sender, amount);
        _transfer(from, to, amount);
        return true;
    }

    // ============ Internal Functions ============

    /**
     * @notice 内部转账函数
     * @dev 转账时将 amount 转换为 shares 进行操作
     */
    function _transfer(address from, address to, uint256 amount) internal {
        require(from != address(0), "ERC20: transfer from zero address");
        require(to != address(0), "ERC20: transfer to zero address");

        // 将金额转换为份额
        uint256 sharesToTransfer = _balanceToShares(amount);

        uint256 fromShares = _shares[from];
        require(
            fromShares >= sharesToTransfer,
            "ERC20: transfer amount exceeds balance"
        );

        unchecked {
            _shares[from] = fromShares - sharesToTransfer;
        }
        _shares[to] += sharesToTransfer;

        emit Transfer(from, to, amount);
    }

    /**
     * @notice 内部授权函数
     */
    function _approve(address owner, address spender, uint256 amount) internal {
        require(owner != address(0), "ERC20: approve from zero address");
        require(spender != address(0), "ERC20: approve to zero address");

        _allowances[owner][spender] = amount;
        emit Approval(owner, spender, amount);
    }

    /**
     * @notice 消耗授权额度
     */
    function _spendAllowance(
        address owner,
        address spender,
        uint256 amount
    ) internal {
        uint256 currentAllowance = _allowances[owner][spender];
        if (currentAllowance != type(uint256).max) {
            require(
                currentAllowance >= amount,
                "ERC20: insufficient allowance"
            );
            unchecked {
                _approve(owner, spender, currentAllowance - amount);
            }
        }
    }
}
