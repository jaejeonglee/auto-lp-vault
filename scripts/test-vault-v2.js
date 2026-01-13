// scripts/test-vault.js
const { ethers } = require("hardhat");

async function main() {
  console.log("🧪 AutoLPVaultV2 전체 테스트 시작\n");
  console.log("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━\n");

  const VAULT_ADDRESS = process.env.VAULT_V2_ADDRESS || "";

  if (!VAULT_ADDRESS) {
    console.error("❌ VAULT_ADDRESS가 설정되지 않았습니다!");
    console.log("먼저 배포 스크립트를 실행하고, .env에 주소를 추가하세요:");
    console.log("VAULT_ADDRESS=0x...");
    return;
  }

  const USDC = "0x1c7D4B196Cb0C7B01d743Fbc6116a902379C7238"; // USDC 주소

  const [deployer] = await ethers.getSigners();
  console.log("테스트 계정:", deployer.address);
  console.log(
    "ETH 잔액:",
    ethers.formatEther(await ethers.provider.getBalance(deployer.address)),
    "ETH\n"
  );

  // 컨트랙트 연결
  const vault = await ethers.getContractAt("AutoLPVaultV2", VAULT_ADDRESS);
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
  console.log("📊 STEP 1: 초기 상태 확인");
  console.log("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━\n");

  const decimals = await usdc.decimals();
  const usdcBalance = await usdc.balanceOf(deployer.address);
  const totalAssets = await vault.totalAssets();
  const totalSupply = await vault.totalSupply();
  const myStBalance = await vault.balanceOf(deployer.address);

  console.log(
    "내 USDC 잔액:",
    ethers.formatUnits(usdcBalance, decimals),
    "USDC"
  );
  console.log("Vault LP 보유:", ethers.formatEther(totalAssets));
  console.log("총 stToken 발행:", ethers.formatEther(totalSupply));
  console.log("내 stToken 잔액:", ethers.formatEther(myStBalance), "\n");

  if (usdcBalance === 0n) {
    console.error("❌ USDC가 없습니다!");
    console.log("Circle Faucet에서 USDC를 받으세요:");
    console.log("https://faucet.circle.com/\n");
    return;
  }

  console.log("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━");
  console.log("📊 STEP 2: 예치 테스트");
  console.log("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━\n");

  // 예치할 금액 (보유 USDC의 10% 또는 최대 100 USDC)
  const maxDeposit = ethers.parseUnits("100", decimals);
  const depositAmount =
    usdcBalance < maxDeposit ? usdcBalance / 10n : maxDeposit;

  console.log(
    "예치 금액:",
    ethers.formatUnits(depositAmount, decimals),
    "USDC\n"
  );

  // Approve 확인
  const allowance = await usdc.allowance(deployer.address, VAULT_ADDRESS);
  if (allowance < depositAmount) {
    console.log("🔐 USDC Approve 실행 중...");
    const approveTx = await usdc.approve(VAULT_ADDRESS, ethers.MaxUint256);
    await approveTx.wait();
    console.log("✅ Approve 완료\n");
  } else {
    console.log("✅ 이미 Approve 되어 있음\n");
  }

  // 예치 실행
  console.log("💰 예치 실행 중...");
  const depositTx = await vault.deposit(depositAmount, 0);
  const receipt = await depositTx.wait();

  // 이벤트에서 정보 추출
  const depositEvent = receipt.logs.find((log) => {
    try {
      return vault.interface.parseLog(log)?.name === "Deposited";
    } catch {
      return false;
    }
  });

  if (depositEvent) {
    const parsed = vault.interface.parseLog(depositEvent);
    console.log("✅ 예치 성공!");
    console.log(
      "   입금한 USDC:",
      ethers.formatUnits(parsed.args.amountA, decimals)
    );
    console.log("   받은 LP:", ethers.formatEther(parsed.args.lpAmount));
    console.log(
      "   받은 stToken:",
      ethers.formatEther(parsed.args.stTokenAmount)
    );
  }
  console.log("");

  console.log("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━");
  console.log("📊 STEP 3: 예치 후 상태 확인");
  console.log("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━\n");

  const usdcBalanceAfter = await usdc.balanceOf(deployer.address);
  const totalAssetsAfter = await vault.totalAssets();
  const totalSupplyAfter = await vault.totalSupply();
  const myStBalanceAfter = await vault.balanceOf(deployer.address);

  console.log(
    "내 USDC 잔액:",
    ethers.formatUnits(usdcBalanceAfter, decimals),
    "USDC"
  );
  console.log("Vault LP 보유:", ethers.formatEther(totalAssetsAfter));
  console.log("총 stToken 발행:", ethers.formatEther(totalSupplyAfter));
  console.log("내 stToken 잔액:", ethers.formatEther(myStBalanceAfter), "\n");

  // 환율 계산
  if (totalSupplyAfter > 0n) {
    const rate = (totalAssetsAfter * ethers.parseEther("1")) / totalSupplyAfter;
    console.log("📈 현재 환율: 1 stToken = ", ethers.formatEther(rate), "LP\n");
  }

  console.log("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━");
  console.log("📊 STEP 4: 부분 출금 테스트 (50%)");
  console.log("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━\n");

  const withdrawAmount = myStBalanceAfter / 2n; // 50% 출금
  console.log("출금할 stToken:", ethers.formatEther(withdrawAmount), "\n");

  console.log("💸 출금 실행 중...");
  const withdrawTx = await vault.withdraw(withdrawAmount, 0);
  const withdrawReceipt = await withdrawTx.wait();

  const withdrawEvent = withdrawReceipt.logs.find((log) => {
    try {
      return vault.interface.parseLog(log)?.name === "Withdrawn";
    } catch {
      return false;
    }
  });

  if (withdrawEvent) {
    const parsed = vault.interface.parseLog(withdrawEvent);
    console.log("✅ 출금 성공!");
    console.log(
      "   소각한 stToken:",
      ethers.formatEther(parsed.args.stTokenAmount)
    );
    console.log("   제거한 LP:", ethers.formatEther(parsed.args.lpAmount));
    console.log(
      "   받은 USDC:",
      ethers.formatUnits(parsed.args.amountA, decimals)
    );
  }
  console.log("");

  console.log("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━");
  console.log("📊 STEP 5: 최종 상태 확인");
  console.log("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━\n");

  const usdcBalanceFinal = await usdc.balanceOf(deployer.address);
  const totalAssetsFinal = await vault.totalAssets();
  const totalSupplyFinal = await vault.totalSupply();
  const myStBalanceFinal = await vault.balanceOf(deployer.address);

  console.log(
    "내 USDC 잔액:",
    ethers.formatUnits(usdcBalanceFinal, decimals),
    "USDC"
  );
  console.log("Vault LP 보유:", ethers.formatEther(totalAssetsFinal));
  console.log("총 stToken 발행:", ethers.formatEther(totalSupplyFinal));
  console.log("내 stToken 잔액:", ethers.formatEther(myStBalanceFinal), "\n");

  // 손익 계산
  const usdcChange = usdcBalanceFinal - usdcBalance;
  const percentChange =
    usdcBalance > 0n ? (usdcChange * 10000n) / usdcBalance : 0n;

  console.log("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━");
  console.log("📈 손익 계산");
  console.log("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━\n");
  console.log("처음 USDC:", ethers.formatUnits(usdcBalance, decimals));
  console.log("최종 USDC:", ethers.formatUnits(usdcBalanceFinal, decimals));
  console.log("변화량:", ethers.formatUnits(usdcChange, decimals), "USDC");
  console.log("변화율:", (Number(percentChange) / 100).toFixed(2), "%\n");

  if (usdcChange >= 0n) {
    console.log("✅ 수익 발생 (또는 동일)");
  } else {
    console.log("⚠️  손실 발생 (슬리피지 또는 IL)");
  }

  console.log("\n🎉 전체 테스트 완료!");
  console.log("\n💡 참고:");
  console.log("- 실제 수익은 시간이 지나야 발생합니다 (LP 수수료 누적)");
  console.log("- 지금 손실이 나왔다면 스왑 슬리피지 때문입니다");
  console.log("- 남은 stToken으로 나중에 다시 출금 가능합니다");
}

main()
  .then(() => process.exit(0))
  .catch((error) => {
    console.error(error);
    process.exit(1);
  });
