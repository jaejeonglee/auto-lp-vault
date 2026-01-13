# Auto LP Vault 테스트 가이드

Auto LP Vault의 테스트를 위한 개요, 환경 설정, 실행 방법 및 예상 결과를 설명합니다.

## 1. 프로젝트 개요 (Overview)

**Auto LP Vault**는 **사용자가 복잡한 과정 없이 단일 자산(예: USDC)만 예치하면, 프로토콜이 자동으로 스왑과 유동성 공급을 수행하고, 그에 상응하는 지분 토큰(stToken)을 발행**해주는 컨트랙트입니다.

사용자는 유동성 공급을 위해 직접 스왑할 필요가 없으며 직접 유동성 공급을 진행하며 관리하지 않아도 됩니다. Auto LP Vault 컨트랙트가 이 과정을 자동으로 처리합니다.

- **AutoLPVaultV2**: Uniswap V2 기반 (50:50 비율 자동 스왑 및 예치)
- **AutoLPVaultV3**: Uniswap V3 기반 (포지션 기반 유동성 공급, NonfungiblePositionManager 연동)

## 2. 테스트 목적

본 테스트는 다음 항목을 검증합니다.

1.  **배포**: Sepolia 테스트넷에 컨트랙트가 정상적으로 배포되는지 확인.
2.  **예치**: USDC 단일 자산 입금 시, 적절한 비율로 스왑되어 LP가 생성되고, 사용자에게 지분 토큰(stToken)이 발행되는지 확인.
3.  **출금**: stToken 반납 시, LP가 해제되고 USDC로 정상 환전되어 출금되는지 확인.
4.  **수익/손실 계산**: 예치 및 출금 과정에서의 슬리피지 및 수수료 로직 확인.

## 3. 사전 준비

테스트를 수행하기 위해 다음 환경이 준비되어야 합니다.

### 환경 변수 설정 (.env)

프로젝트 루트의 `.env` 파일에 다음 정보가 입력되어 있어야 합니다.

```ini
# Alchemy 또는 Infura 등의 Sepolia RPC URL
SEPOLIA_RPC_URL=

# 테스트용 지갑 개인키 (가스비용 ETH 및 테스트용 USDC 보유 필수)
PRIVATE_KEY=

# 배포 후 자동 입력 또는 수동 입력 필요 (테스트 스크립트 실행 시 사용)
VAULT_V2_ADDRESS=
VAULT_V3_ADDRESS=
```

### 테스트 자원 확보

테스트를 원활하게 진행하기 위해 **반드시 사전에 충분한 Sepolia ETH와 USDC를 확보**해 두어야 합니다.

**1. Sepolia ETH (가스비 용도)**

- [https://testnet.help/en/ethfaucet/sepolia](https://testnet.help/en/ethfaucet/sepolia) (0.0001 ETH)
- [https://sepolia-faucet.pk910.de](https://sepolia-faucet.pk910.de/) (PoW 방식)

**2. Sepolia USDC (예치 테스트 용도)**

- [https://faucet.circle.com](https://faucet.circle.com/) (Sepolia USDC 공식 Faucet)

---

## 4. 테스트 절차

### 1단계: 패키지 설치

```bash
npm install
```

### 2단계: 컨트랙트 배포 (Deployment)

테스트를 수행하기 전, 컨트랙트를 배포합니다.

**V2 Vault 배포:**

```bash
npx hardhat run scripts/deploy-vault-v2.js --network sepolia
```

**V3 Vault 배포:**

```bash
npx hardhat run scripts/deploy-vault-v3.js --network sepolia
```

> **중요**: 배포가 완료되면 콘솔에 출력된 **Vault Contract Address**를 복사하여 `.env` 파일의 `VAULT_V2_ADDRESS` 또는 `VAULT_V3_ADDRESS`에 입력하고 저장합니다.

### 3단계: V2 Vault 기능 테스트

배포된 V2 Vault에 대해 예치 및 출금 시나리오를 실행합니다.

**실행 명령어:**

```bash
npx hardhat run scripts/test-vault-v2.js --network sepolia
```

**주요 점검 항목:**

- [ ] **Step 1 (초기 상태)**: 지갑의 USDC 잔액과 Vault 상태가 정상 출력되는가
- [ ] **Step 2 (예치)**: USDC `Approve` 후 `Deposit` 트랜잭션이 성공하는가
- [ ] **Step 3 (예치 후)**: `stToken` 잔액이 증가하고 `Vault LP`가 증가했는가
- [ ] **Step 4 (출금)**: 보유 `stToken`의 50% 출금 시 USDC가 지갑으로 돌아오는가

### 4단계: V3 Vault 기능 테스트

배포된 V3 Vault에 대해 예치 시나리오를 실행합니다.

**실행 명령어:**

```bash
npx hardhat run scripts/test-vault-v3.js --network sepolia
```

**주요 점검 항목:**

- [ ] **사전 확인**: USDC 잔액 및 Allowance 확인
- [ ] **Gas Estimate**: 예치 트랜잭션의 가스비 추정이 정상적으로 이루어지는가
- [ ] **Deposit**: 0.1 USDC 소액 예치 시 Uniswap V3 Position(NFT)이 생성되고 `stToken`이 발행되는가

---
