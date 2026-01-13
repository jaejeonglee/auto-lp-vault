// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC721/IERC721Receiver.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "@openzeppelin/contracts/access/Ownable.sol";

interface IUniswapV3Pool {
    function swap(
        address recipient,
        bool zeroForOne,
        int256 amountSpecified,
        uint160 sqrtPriceLimitX96,
        bytes calldata data
    ) external returns (int256 amount0, int256 amount1);
    function token0() external view returns (address);
    function token1() external view returns (address);
    function fee() external view returns (uint24);
}

interface IUniswapV3Factory {
    function getPool(address tokenA, address tokenB, uint24 fee) external view returns (address pool);
}

interface INonfungiblePositionManager {
    function factory() external view returns (address);
    
    struct MintParams {
        address token0;
        address token1;
        uint24 fee;
        int24 tickLower;
        int24 tickUpper;
        uint256 amount0Desired;
        uint256 amount1Desired;
        uint256 amount0Min;
        uint256 amount1Min;
        address recipient;
        uint256 deadline;
    }
    
    struct IncreaseLiquidityParams {
        uint256 tokenId;
        uint256 amount0Desired;
        uint256 amount1Desired;
        uint256 amount0Min;
        uint256 amount1Min;
        uint256 deadline;
    }
    
    struct DecreaseLiquidityParams {
        uint256 tokenId;
        uint128 liquidity;
        uint256 amount0Min;
        uint256 amount1Min;
        uint256 deadline;
    }
    
    struct CollectParams {
        uint256 tokenId;
        address recipient;
        uint128 amount0Max;
        uint128 amount1Max;
    }
    
    function mint(MintParams calldata params) external payable returns (
        uint256 tokenId,
        uint128 liquidity,
        uint256 amount0,
        uint256 amount1
    );
    
    function increaseLiquidity(IncreaseLiquidityParams calldata params) external payable returns (
        uint128 liquidity,
        uint256 amount0,
        uint256 amount1
    );
    
    function decreaseLiquidity(DecreaseLiquidityParams calldata params) external payable returns (
        uint256 amount0,
        uint256 amount1
    );
    
    function collect(CollectParams calldata params) external payable returns (
        uint256 amount0,
        uint256 amount1
    );
    
    function positions(uint256 tokenId) external view returns (
        uint96 nonce,
        address operator,
        address token0,
        address token1,
        uint24 fee,
        int24 tickLower,
        int24 tickUpper,
        uint128 liquidity,
        uint256 feeGrowthInside0LastX128,
        uint256 feeGrowthInside1LastX128,
        uint128 tokensOwed0,
        uint128 tokensOwed1
    );
}

/**
 * @title AutoLPVaultV3
 * @notice USDC를 받아서 자동으로 Uniswap V3 포지션 생성 및 관리
 * @dev SwapRouter 의존성을 제거하고 Pool 직접 상호작용으로 변경
 */
contract AutoLPVaultV3 is ERC20, Ownable, ReentrancyGuard, IERC721Receiver {
    
    INonfungiblePositionManager public immutable positionManager;
    address public immutable factory;
    
    address public immutable tokenA;  // USDC
    address public immutable tokenB;  // WETH
    uint24 public immutable poolFee;
    
    // 가격 범위
    int24 public tickLower;
    int24 public tickUpper;
    int24 public tickSpacing;
    
    // 공유 포지션 NFT
    uint256 public sharedPositionId;
    bool public positionInitialized;
    
    event Deposited(
        address indexed user,
        uint256 amountA,
        uint128 liquidity,
        uint256 stTokenAmount
    );
    
    event Withdrawn(
        address indexed user,
        uint256 stTokenAmount,
        uint128 liquidity,
        uint256 amountA
    );
    
    event FeesCompounded(
        uint256 fee0,
        uint256 fee1,
        uint128 liquidityAdded
    );
    
    event RangeUpdated(int24 newTickLower, int24 newTickUpper);
    
    constructor(
        address _swapRouter, // Unused but kept for interface compatibility if needed, or remove
        address _positionManager,
        address _tokenA,
        address _tokenB,
        uint24 _poolFee,
        int24 _tickLower,
        int24 _tickUpper,
        string memory _name,
        string memory _symbol
    ) ERC20(_name, _symbol) Ownable(msg.sender) {
        // require(_swapRouter != address(0), "Invalid router"); // Removed dependency
        require(_positionManager != address(0), "Invalid position manager");
        require(_tokenA != address(0), "Invalid tokenA");
        require(_tokenB != address(0), "Invalid tokenB");
        
        positionManager = INonfungiblePositionManager(_positionManager);
        factory = positionManager.factory();
        
        tokenA = _tokenA;
        tokenB = _tokenB;
        poolFee = _poolFee;
        
        // Tick spacing 설정
        if (_poolFee == 500) tickSpacing = 10;
        else if (_poolFee == 3000) tickSpacing = 60;
        else if (_poolFee == 10000) tickSpacing = 200;
        else revert("Invalid fee tier");
        
        _setTickRange(_tickLower, _tickUpper);
    }
    
    /**
     * @notice 현재 포지션의 총 유동성
     */
    function totalAssets() public view returns (uint128) {
        if (!positionInitialized) return 0;
        
        (,,,,,,, uint128 liquidity,,,,) = positionManager.positions(sharedPositionId);
        return liquidity;
    }
    
    /**
     * @notice USDC 예치
     */
    function deposit(uint256 amountA, uint128 minLiquidity) 
        external 
        nonReentrant 
        returns (uint256 shares) 
    {
        require(amountA > 0, "Zero amount");
        
        // 1. USDC 전송
        IERC20(tokenA).transferFrom(msg.sender, address(this), amountA);
        
        // 2. 스왑
        uint256 halfA = amountA / 2;
        uint256 amountB = _swapAToB(halfA);
        uint256 remainingA = amountA - halfA;
        
        // 3. token0, token1 순서 정렬
        (address token0, address token1) = tokenA < tokenB ? (tokenA, tokenB) : (tokenB, tokenA);
        (uint256 amount0, uint256 amount1) = tokenA < tokenB 
            ? (remainingA, amountB) 
            : (amountB, remainingA);
        
        // 4. 유동성 추가
        uint128 liquidityBefore = totalAssets();
        uint128 liquidityAdded;
        
        if (!positionInitialized) {
            // 첫 예치: 새 포지션 생성
            liquidityAdded = _mintPosition(token0, token1, amount0, amount1);
            positionInitialized = true;
        } else {
            // 추가 예치: 기존 포지션에 추가
            liquidityAdded = _increaseLiquidity(amount0, amount1);
        }
        
        require(liquidityAdded >= minLiquidity, "Slippage too high");
        
        // 5. stToken 발행
        uint256 currentTotalSupply = totalSupply();
        
        if (currentTotalSupply == 0) {
            shares = uint256(liquidityAdded);
        } else {
            shares = (uint256(liquidityAdded) * currentTotalSupply) / uint256(liquidityBefore);
        }
        
        require(shares > 0, "Zero shares");
        _mint(msg.sender, shares);
        
        emit Deposited(msg.sender, amountA, liquidityAdded, shares);
        
        return shares;
    }
    
    // ... withdraw, compoundFees ...
    
    function withdraw(uint256 stTokenAmount, uint256 minAmountA) 
        external 
        nonReentrant 
        returns (uint256 totalA) 
    {
        // ... (implementation same as before until swap)
        require(stTokenAmount > 0, "Zero amount");
        require(balanceOf(msg.sender) >= stTokenAmount, "Insufficient balance");
        require(positionInitialized, "No position");
        
        uint128 totalLiquidity = totalAssets();
        uint256 currentTotalSupply = totalSupply();
        
        uint128 liquidityToRemove = uint128(
            (uint256(totalLiquidity) * stTokenAmount) / currentTotalSupply
        );
        require(liquidityToRemove > 0, "Zero liquidity");
        
        _burn(msg.sender, stTokenAmount);
        
        (uint256 amount0, uint256 amount1) = positionManager.decreaseLiquidity(
            INonfungiblePositionManager.DecreaseLiquidityParams({
                tokenId: sharedPositionId,
                liquidity: liquidityToRemove,
                amount0Min: 0,
                amount1Min: 0,
                deadline: block.timestamp
            })
        );
        
        (uint256 collected0, uint256 collected1) = positionManager.collect(
            INonfungiblePositionManager.CollectParams({
                tokenId: sharedPositionId,
                recipient: address(this),
                amount0Max: type(uint128).max,
                amount1Max: type(uint128).max
            })
        );
        
        (uint256 receivedA, uint256 receivedB) = tokenA < tokenB
            ? (collected0, collected1)
            : (collected1, collected0);
        
        uint256 swappedA = 0;
        if (receivedB > 0) {
            swappedA = _swapBToA(receivedB);
        }
        
        totalA = receivedA + swappedA;
        require(totalA >= minAmountA, "Slippage too high");
        
        IERC20(tokenA).transfer(msg.sender, totalA);
        
        emit Withdrawn(msg.sender, stTokenAmount, liquidityToRemove, totalA);
        
        return totalA;
    }

    function compoundFees() external nonReentrant returns (uint128) {
        require(positionInitialized, "No position");
        
        (uint256 fee0, uint256 fee1) = positionManager.collect(
            INonfungiblePositionManager.CollectParams({
                tokenId: sharedPositionId,
                recipient: address(this),
                amount0Max: type(uint128).max,
                amount1Max: type(uint128).max
            })
        );
        
        if (fee0 == 0 && fee1 == 0) {
            return 0;
        }
        
        IERC20(tokenA < tokenB ? tokenA : tokenB).approve(address(positionManager), fee0);
        IERC20(tokenA < tokenB ? tokenB : tokenA).approve(address(positionManager), fee1);
        
        (uint128 liquidityAdded,,) = positionManager.increaseLiquidity(
            INonfungiblePositionManager.IncreaseLiquidityParams({
                tokenId: sharedPositionId,
                amount0Desired: fee0,
                amount1Desired: fee1,
                amount0Min: 0,
                amount1Min: 0,
                deadline: block.timestamp
            })
        );
        
        emit FeesCompounded(fee0, fee1, liquidityAdded);
        
        return liquidityAdded;
    }

    function _swapAToB(uint256 amountA) private returns (uint256) {
        address pool = IUniswapV3Factory(factory).getPool(tokenA, tokenB, poolFee);
        require(pool != address(0), "Pool not found");
        
        // Check sorting for zeroForOne
        // If tokenA < tokenB, tokenA is token0. We are selling token0 -> zeroForOne = true.
        bool zeroForOne = tokenA < tokenB;
        
        (int256 amount0, int256 amount1) = IUniswapV3Pool(pool).swap(
            address(this),
            zeroForOne,
            int256(amountA),
            zeroForOne ? 4295128740 : 1461446703485210103287273052203988822378723970341, // Min/Max SqrtPrice + 1/-1
            ""
        );
        
        // If zeroForOne (A->B), amount1 is output (negative of what pool pays us).
        // amount0 is input (positive of what we pay pool).
        // Return positive amount received.
        return uint256(-(zeroForOne ? amount1 : amount0));
    }
    
    function _swapBToA(uint256 amountB) private returns (uint256) {
        address pool = IUniswapV3Factory(factory).getPool(tokenA, tokenB, poolFee);
        require(pool != address(0), "Pool not found");
        
        // If tokenA < tokenB, tokenB is token1. We are selling token1 -> zeroForOne = false.
        bool zeroForOne = !(tokenA < tokenB);
        
        (int256 amount0, int256 amount1) = IUniswapV3Pool(pool).swap(
            address(this),
            zeroForOne,
            int256(amountB),
            zeroForOne ? 4295128740 : 1461446703485210103287273052203988822378723970341,
            ""
        );
        
        return uint256(-(zeroForOne ? amount1 : amount0));
    }
    
    function uniswapV3SwapCallback(
        int256 amount0Delta,
        int256 amount1Delta,
        bytes calldata /* data */
    ) external {
        require(amount0Delta > 0 || amount1Delta > 0, "Invalid callback");
        
        // Security Check: Verify sender is the correct pool
        address pool = IUniswapV3Factory(factory).getPool(tokenA, tokenB, poolFee);
        require(msg.sender == pool, "Unauthorized callback");
        
        // Pay the pool
        if (amount0Delta > 0) {
            IERC20(tokenA < tokenB ? tokenA : tokenB).transfer(msg.sender, uint256(amount0Delta));
        }
        if (amount1Delta > 0) {
            IERC20(tokenA < tokenB ? tokenB : tokenA).transfer(msg.sender, uint256(amount1Delta));
        }
    }
    
    function _mintPosition(
        address token0,
        address token1,
        uint256 amount0,
        uint256 amount1
    ) private returns (uint128) {
        IERC20(token0).approve(address(positionManager), amount0);
        IERC20(token1).approve(address(positionManager), amount1);
        
        (uint256 tokenId, uint128 liquidity,,) = positionManager.mint(
            INonfungiblePositionManager.MintParams({
                token0: token0,
                token1: token1,
                fee: poolFee,
                tickLower: tickLower,
                tickUpper: tickUpper,
                amount0Desired: amount0,
                amount1Desired: amount1,
                amount0Min: 0,
                amount1Min: 0,
                recipient: address(this),
                deadline: block.timestamp
            })
        );
        
        sharedPositionId = tokenId;
        return liquidity;
    }
    
    function _increaseLiquidity(uint256 amount0, uint256 amount1) private returns (uint128) {
        IERC20(tokenA < tokenB ? tokenA : tokenB).approve(address(positionManager), amount0);
        IERC20(tokenA < tokenB ? tokenB : tokenA).approve(address(positionManager), amount1);
        
        (uint128 liquidity,,) = positionManager.increaseLiquidity(
            INonfungiblePositionManager.IncreaseLiquidityParams({
                tokenId: sharedPositionId,
                amount0Desired: amount0,
                amount1Desired: amount1,
                amount0Min: 0,
                amount1Min: 0,
                deadline: block.timestamp
            })
        );
        
        return liquidity;
    }
    
    function _setTickRange(int24 _tickLower, int24 _tickUpper) private {
        require(_tickLower < _tickUpper, "Invalid tick range");
        require(_tickLower % tickSpacing == 0, "Invalid tickLower");
        require(_tickUpper % tickSpacing == 0, "Invalid tickUpper");
        
        tickLower = _tickLower;
        tickUpper = _tickUpper;
        
        emit RangeUpdated(_tickLower, _tickUpper);
    }
    
    function setTickRange(int24 _tickLower, int24 _tickUpper) external onlyOwner {
        require(!positionInitialized, "Position already exists");
        _setTickRange(_tickLower, _tickUpper);
    }
    
    function onERC721Received(address, address, uint256, bytes calldata) 
        external 
        pure 
        override 
        returns (bytes4) 
    {
        return this.onERC721Received.selector;
    }
}