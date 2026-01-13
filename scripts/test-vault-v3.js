// scripts/debug-deposit.js
const { ethers } = require("hardhat");

async function main() {
  console.log("🔍 V3 예치 테스트\n");

  const VAULT_V3_ADDRESS = process.env.VAULT_V3_ADDRESS;
  const USDC = "0x1c7D4B196Cb0C7B01d743Fbc6116a902379C7238";

  const [signer] = await ethers.getSigners();

  const vault = await ethers.getContractAt("AutoLPVaultV3", VAULT_V3_ADDRESS);
  const usdc = await ethers.getContractAt(
    [
      "function balanceOf(address) view returns (uint256)",
      "function decimals() view returns (uint8)",
      "function approve(address, uint256) returns (bool)",
      "function allowance(address, address) view returns (uint256)",
    ],
    USDC
  );

  console.log("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━");
  console.log("📊 사전 확인");
  console.log("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━\n");

  const decimals = await usdc.decimals();
  const balance = await usdc.balanceOf(signer.address);
  const allowance = await usdc.allowance(signer.address, VAULT_V3_ADDRESS);

  console.log("USDC 잔액:", ethers.formatUnits(balance, decimals));
  console.log("Allowance:", ethers.formatUnits(allowance, decimals));
  console.log("");

  // 작은 금액으로 테스트
  const depositAmount = ethers.parseUnits("0.1", decimals);

  console.log("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━");
  console.log("📊 예치 시뮬레이션 (0.1 USDC)");
  console.log("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━\n");

  if (allowance < depositAmount) {
    console.log("🔐 Approve 필요...");
    const approveTx = await usdc.approve(VAULT_V3_ADDRESS, ethers.MaxUint256);
    await approveTx.wait();
    console.log("✅ Approve 완료\n");
  }

  console.log("💰 예치 시도 중...");

  try {
    // Gas estimate로 먼저 확인
    const gasEstimate = await vault.deposit.estimateGas(depositAmount, 0);
    console.log("✅ Gas estimate 성공:", gasEstimate.toString());
    console.log("");

    // 실제 예치
    console.log("실제 트랜잭션 전송 중...");
    const tx = await vault.deposit(depositAmount, 0, {
      gasLimit: (gasEstimate * 120n) / 100n, // 20% 여유
    });

    console.log("트랜잭션 해시:", tx.hash);
    console.log("대기 중...");

    const receipt = await tx.wait();
    console.log("✅ 예치 성공!");
    console.log("Gas 사용:", receipt.gasUsed.toString());

    const depositEvent = receipt.logs.find((log) => {
      try {
        return vault.interface.parseLog(log)?.name === "Deposited";
      } catch {
        return false;
      }
    });

    if (depositEvent) {
      const parsed = vault.interface.parseLog(depositEvent);
      console.log("\n📊 결과:");
      console.log(
        "   입금:",
        ethers.formatUnits(parsed.args.amountA, decimals),
        "USDC"
      );
      console.log("   Liquidity:", parsed.args.liquidity.toString());
      console.log("   stToken:", ethers.formatEther(parsed.args.stTokenAmount));
    }
  } catch (error) {
    console.error("\n❌ 에러 발생!");
    console.error("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━\n");

    // 에러 메시지 파싱
    if (error.data) {
      console.log("Error data:", error.data);
    }

    if (error.message) {
      console.log("Error message:", error.message);
    }

    // Revert reason 추출 시도
    if (error.reason) {
      console.log("\n🔍 Revert Reason:", error.reason);
    }

    // Call exception 데이터 확인
    if (error.error) {
      console.log("\n🔍 Error details:", JSON.stringify(error.error, null, 2));
    }

    // 추가 디버깅 힌트 제공
    console.log("\n💡 가능한 원인:");
    console.log("1. 풀의 유동성 부족");
    console.log("2. 스왑 슬리피지가 너무 큼");
    console.log("3. Position Manager 권한 문제");
    console.log("4. 가스 부족");
    console.log("5. 컨트랙트 버그");
  }
}

main()
  .then(() => process.exit(0))
  .catch((error) => {
    console.error(error);
    process.exit(1);
  });
