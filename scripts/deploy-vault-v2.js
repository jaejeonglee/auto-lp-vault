// scripts/deploy-vault.js
const { ethers } = require("hardhat");

async function main() {
  console.log("🚀 AutoLPVaultV2 배포 시작 (USDC/WETH)\n");

  // Sepolia Uniswap V2 주소
  const ROUTER = "0xC532a74256D3Db42D0Bf7a0400fEFDbad7694008";
  const FACTORY = "0x7E0987E5b3a30e3f2828572Bb659A548460a3003";

  const USDC = "0x1c7D4B196Cb0C7B01d743Fbc6116a902379C7238";
  const WETH = "0xfFf9976782d46CC05630D1f6eBAb18b2324d6B14";

  const [deployer] = await ethers.getSigners();
  console.log("배포 계정:", deployer.address);

  const balance = await ethers.provider.getBalance(deployer.address);
  console.log("ETH 잔액:", ethers.formatEther(balance), "ETH");

  if (balance < ethers.parseEther("0.01")) {
    console.error("\n❌ ETH가 부족합니다.");
    return;
  }

  // Uniswap 페어 확인
  console.log("📍 STEP 1: Uniswap 페어 확인...");
  const factory = await ethers.getContractAt(
    ["function getPair(address, address) view returns (address)"],
    FACTORY
  );

  const pairAddress = await factory.getPair(USDC, WETH);
  console.log("   USDC/WETH 페어:", pairAddress);

  if (pairAddress === ethers.ZeroAddress) {
    console.error("\n❌ USDC/WETH 페어가 존재하지 않습니다!");
    return;
  }
  console.log("✅ 페어 존재 확인\n");

  // USDC 잔액 확인
  console.log("📍 STEP 2: USDC 잔액 확인...");
  const usdc = await ethers.getContractAt(
    [
      "function balanceOf(address) view returns (uint256)",
      "function decimals() view returns (uint8)",
    ],
    USDC
  );

  const usdcBalance = await usdc.balanceOf(deployer.address);
  const usdcDecimals = await usdc.decimals();
  console.log(
    "   현재 USDC 잔액:",
    ethers.formatUnits(usdcBalance, usdcDecimals),
    "USDC"
  );

  if (usdcBalance === 0n) {
    console.log("\n⚠️  USDC가 없습니다.");
  } else {
    console.log("✅ USDC 확인 완료");
  }

  // Deploy Vault V2
  console.log("📍 STEP 3: AutoLPVaultV2 배포 중...");
  const AutoLPVaultV2 = await ethers.getContractFactory("AutoLPVaultV2");

  const vault = await AutoLPVaultV2.deploy(
    ROUTER,
    FACTORY,
    USDC, // tokenA = USDC (유저가 입금할 토큰)
    WETH, // tokenB = WETH (페어 토큰)
    "Staked USDC-WETH LP",
    "stUSDC"
  );

  await vault.waitForDeployment();
  const vaultAddress = await vault.getAddress();

  console.log("✅ Vault 배포 완료:", vaultAddress);

  console.log("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━");
  console.log("📋 배포 완료 정보");
  console.log("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━");
  console.log("Vault Address:    ", vaultAddress);
  console.log("Token A (입금):   ", USDC, "(USDC)");
  console.log("Token B (페어):   ", WETH, "(WETH)");
  console.log("LP Pair:          ", pairAddress);
  console.log("Router:           ", ROUTER);
  console.log("Factory:          ", FACTORY);
  console.log("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━");

  console.log("🎉 배포 완료!");

  console.log("📝 .env에 추가:");
  console.log(`VAULT_V2_ADDRESS=${vaultAddress}`);
}

main()
  .then(() => process.exit(0))
  .catch((error) => {
    console.error(error);
    process.exit(1);
  });
