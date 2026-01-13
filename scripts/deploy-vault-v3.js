// scripts/deploy-vault-v3.js
const { ethers } = require("hardhat");

async function main() {
  console.log("🚀 AutoLPVaultV3 배포 시작 (USDC/WETH)\n");

  // Sepolia Uniswap V3 주소
  const SWAP_ROUTER = "0xE592427A0AEce92De3Edee1F18E0157C05861564";
  const POSITION_MANAGER = "0x1238536071E1c677A632429e3655c799b22cDA52";

  const USDC = "0x1c7D4B196Cb0C7B01d743Fbc6116a902379C7238";
  const WETH = "0xfFf9976782d46CC05630D1f6eBAb18b2324d6B14";
  const POOL_FEE = 3000; // 0.3%

  const [deployer] = await ethers.getSigners();
  console.log("배포 계정:", deployer.address);

  const balance = await ethers.provider.getBalance(deployer.address);
  console.log("ETH 잔액:", ethers.formatEther(balance), "ETH\n");

  if (balance < ethers.parseEther("0.01")) {
    console.error("❌ ETH가 부족합니다.");
    return;
  }

  // Tick 범위 계산
  const tickLower = -887220; // 매우 넓은 범위로 진행
  const tickUpper = 887220;

  console.log("📍 배포 설정:");
  console.log("   Pool Fee:", POOL_FEE / 10000, "%");
  console.log("   Tick Range:", tickLower, "~", tickUpper);

  console.log("📦 AutoLPVaultV3 배포 중...");
  const AutoLPVaultV3 = await ethers.getContractFactory("AutoLPVaultV3");

  const vault = await AutoLPVaultV3.deploy(
    SWAP_ROUTER,
    POSITION_MANAGER,
    USDC,
    WETH,
    POOL_FEE,
    tickLower,
    tickUpper,
    "Staked USDC-WETH LP V3",
    "stUSDC-WETH-V3"
  );

  await vault.waitForDeployment();
  const vaultAddress = await vault.getAddress();

  console.log("✅ Vault V3 배포 완료:", vaultAddress);

  console.log("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━");
  console.log("📋 배포 정보");
  console.log("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━");
  console.log("Vault V3 Address: ", vaultAddress);
  console.log("Swap Router:      ", SWAP_ROUTER);
  console.log("Position Manager: ", POSITION_MANAGER);
  console.log("Token A (USDC):   ", USDC);
  console.log("Token B (WETH):   ", WETH);
  console.log("Pool Fee:         ", POOL_FEE);
  console.log("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━");

  console.log("🎉 배포 완료!");

  console.log("📝 .env에 추가:");
  console.log(`VAULT_V3_ADDRESS=${vaultAddress}`);
}

main()
  .then(() => process.exit(0))
  .catch((error) => {
    console.error(error);
    process.exit(1);
  });
