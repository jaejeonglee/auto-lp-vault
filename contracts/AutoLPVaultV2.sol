// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

interface IUniswapV2Router02 {
    function swapExactTokensForTokens(
        uint amountIn,
        uint amountOutMin,
        address[] calldata path,
        address to,
        uint deadline
    ) external returns (uint[] memory amounts);
    
    function addLiquidity(
        address tokenA,
        address tokenB,
        uint amountADesired,
        uint amountBDesired,
        uint amountAMin,
        uint amountBMin,
        address to,
        uint deadline
    ) external returns (uint amountA, uint amountB, uint liquidity);
    
    function removeLiquidity(
        address tokenA,
        address tokenB,
        uint liquidity,
        uint amountAMin,
        uint amountBMin,
        address to,
        uint deadline
    ) external returns (uint amountA, uint amountB);
}

interface IUniswapV2Factory {
    function getPair(address tokenA, address tokenB) external view returns (address pair);
}

/**
 * @title AutoLPVaultV2
 * @notice USDC를 받아서 자동으로 USDC/WETH LP를 만들고, 출금 시 다시 USDC로 반환
 * @dev stToken은 ERC20으로 자유롭게 거래 가능
 */
contract AutoLPVaultV2 is ERC20, ReentrancyGuard {
    
    IUniswapV2Router02 public immutable router;
    IUniswapV2Factory public immutable factory;
    
    address public immutable tokenA;  // USDC (유저가 입금/출금)
    address public immutable tokenB;  // WETH (페어 토큰)
    address public immutable lpToken; // LP 토큰 주소
    
    event Deposited(
        address indexed user,
        uint256 amountA,
        uint256 lpAmount,
        uint256 stTokenAmount
    );
    
    event Withdrawn(
        address indexed user,
        uint256 stTokenAmount,
        uint256 lpAmount,
        uint256 amountA
    );
    
    constructor(
        address _router,
        address _factory,
        address _tokenA,
        address _tokenB,
        string memory _name,
        string memory _symbol
    ) ERC20(_name, _symbol) {
        require(_router != address(0), "Invalid router");
        require(_factory != address(0), "Invalid factory");
        require(_tokenA != address(0), "Invalid tokenA");
        require(_tokenB != address(0), "Invalid tokenB");
        require(_tokenA != _tokenB, "Tokens must be different");
        
        router = IUniswapV2Router02(_router);
        factory = IUniswapV2Factory(_factory);
        tokenA = _tokenA;
        tokenB = _tokenB;
        
        lpToken = factory.getPair(_tokenA, _tokenB);
        require(lpToken != address(0), "Pair does not exist");
    }
    
    function totalAssets() public view returns (uint256) {
        return IERC20(lpToken).balanceOf(address(this));
    }
    
    function deposit(uint256 amountA, uint256 minLPAmount) 
        external 
        nonReentrant 
        returns (uint256 shares) 
    {
        require(amountA > 0, "Zero amount");
        
        IERC20(tokenA).transferFrom(msg.sender, address(this), amountA);
        
        uint256 halfA = amountA / 2;
        uint256 amountB = _swapAToB(halfA);
        uint256 remainingA = amountA - halfA;
        
        uint256 lpBefore = totalAssets();
        uint256 lpAmount = _addLiquidity(remainingA, amountB);
        
        require(lpAmount >= minLPAmount, "Slippage too high");
        
        uint256 currentTotalSupply = totalSupply();
        
        if (currentTotalSupply == 0) {
            shares = lpAmount;
        } else {
            shares = (lpAmount * currentTotalSupply) / lpBefore;
        }
        
        require(shares > 0, "Zero shares");
        
        _mint(msg.sender, shares);
        
        emit Deposited(msg.sender, amountA, lpAmount, shares);
        
        return shares;
    }
    
    function withdraw(uint256 stTokenAmount, uint256 minAmountA) 
        external 
        nonReentrant 
        returns (uint256 totalA) 
    {
        require(stTokenAmount > 0, "Zero amount");
        require(balanceOf(msg.sender) >= stTokenAmount, "Insufficient balance");
        
        uint256 totalManagedAssets = totalAssets();
        uint256 currentTotalSupply = totalSupply();
        
        uint256 lpAmount = (stTokenAmount * totalManagedAssets) / currentTotalSupply;
        require(lpAmount > 0, "Zero LP amount");
        
        _burn(msg.sender, stTokenAmount);
        
        (uint256 amountA, uint256 amountB) = _removeLiquidity(lpAmount);
        
        uint256 swappedA = 0;
        if (amountB > 0) {
            swappedA = _swapBToA(amountB);
        }
        
        totalA = amountA + swappedA;
        require(totalA >= minAmountA, "Slippage too high");
        
        IERC20(tokenA).transfer(msg.sender, totalA);
        
        emit Withdrawn(msg.sender, stTokenAmount, lpAmount, totalA);
        
        return totalA;
    }
    
    function _swapAToB(uint256 amountA) private returns (uint256) {
        address[] memory path = new address[](2);
        path[0] = tokenA;
        path[1] = tokenB;
        
        IERC20(tokenA).approve(address(router), amountA);
        
        uint[] memory amounts = router.swapExactTokensForTokens(
            amountA,
            0,
            path,
            address(this),
            block.timestamp + 300
        );
        
        return amounts[1];
    }
    
    function _swapBToA(uint256 amountB) private returns (uint256) {
        address[] memory path = new address[](2);
        path[0] = tokenB;
        path[1] = tokenA;
        
        IERC20(tokenB).approve(address(router), amountB);
        
        uint[] memory amounts = router.swapExactTokensForTokens(
            amountB,
            0,
            path,
            address(this),
            block.timestamp + 300
        );
        
        return amounts[1];
    }
    
    function _addLiquidity(uint256 amountA, uint256 amountB) private returns (uint256) {
        IERC20(tokenA).approve(address(router), amountA);
        IERC20(tokenB).approve(address(router), amountB);
        
        (,, uint256 liquidity) = router.addLiquidity(
            tokenA,
            tokenB,
            amountA,
            amountB,
            0,
            0,
            address(this),
            block.timestamp + 300
        );
        
        return liquidity;
    }
    
    function _removeLiquidity(uint256 lpAmount) private returns (uint256, uint256) {
        IERC20(lpToken).approve(address(router), lpAmount);
        
        (uint256 amountA, uint256 amountB) = router.removeLiquidity(
            tokenA,
            tokenB,
            lpAmount,
            0,
            0,
            address(this),
            block.timestamp + 300
        );
        
        return (amountA, amountB);
    }
    
    function previewWithdraw(address account) external view returns (uint256) {
        uint256 userShares = balanceOf(account);
        if (userShares == 0) return 0;
        
        uint256 totalManagedAssets = totalAssets();
        uint256 currentTotalSupply = totalSupply();
        
        if (currentTotalSupply == 0) return 0;
        
        return (userShares * totalManagedAssets) / currentTotalSupply;
    }
}