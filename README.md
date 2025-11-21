# Boring Vault

A simplified version of the Boring Vault ecosystem. This project implements a secure and flexible vault architecture.

## 🧠 How It Works

The Boring Vault architecture separates concerns into distinct contracts to ensure security, flexibility, and efficiency.

### Architecture Diagram

```mermaid
graph TB
    subgraph "Users"
        User["👤 User"]
        Strategist["🎯 Strategist"]
    end

    subgraph "Core Contracts"
        Vault["🏦 BoringVault<br/>(Asset Storage)"]
        Teller["💱 Teller<br/>(Deposit/Withdraw)"]
        Manager["⚙️ Manager<br/>(Strategy Execution)"]
        Accountant["📊 Accountant<br/>(Exchange Rate)"]
        RolesAuth["🛡️ RolesAuthority<br/>(Permissions)"]
    end

    subgraph "External"
        DeFi["🔗 DeFi Protocols<br/>(Uniswap, Aave, etc.)"]
        Oracle["📡 Off-Chain Oracles<br/>(Price Feeds)"]
    end

    %% DEPOSIT FLOW (Green)
    User -->|"🟢 D1: deposit(asset, amount)"| Teller
    Teller -->|"🟢 D2: getRateInQuoteSafe()"| Accountant
    Accountant -->|"🟢 D3: exchange rate"| Teller
    Teller -->|"🟢 D4: check MINTER_ROLE"| RolesAuth
    Teller -->|"🟢 D5: enter() mints shares"| Vault

    %% WITHDRAWAL FLOW (Blue)
    User -.->|"🔵 W1: withdraw(shares)"| Teller
    Teller -.->|"🔵 W2: getRateInQuoteSafe()"| Accountant
    Accountant -.->|"🔵 W3: exchange rate"| Teller
    Teller -.->|"🔵 W4: check BURNER_ROLE"| RolesAuth
    Teller -.->|"🔵 W5: exit() burns shares"| Vault

    %% STRATEGY EXECUTION FLOW (Red)
    Strategist ==>|"🔴 S1: manageVault(target, proof)"| Manager
    Manager ==>|"🔴 S2: verify Merkle proof"| Manager
    Manager ==>|"🔴 S3: check MANAGER_ROLE"| RolesAuth
    Manager ==>|"🔴 S4: manage(target, data)"| Vault
    Vault ==>|"🔴 S5: execute external call"| DeFi

    %% ORACLE UPDATES (Purple)
    Oracle -.->|"📡 price feeds"| Accountant

    %% Styling
    classDef userClass fill:#e1f5ff,stroke:#0288d1,stroke-width:2px
    classDef coreClass fill:#fff3e0,stroke:#f57c00,stroke-width:2px
    classDef externalClass fill:#f3e5f5,stroke:#7b1fa2,stroke-width:2px
    classDef securityClass fill:#ffebee,stroke:#c62828,stroke-width:3px

    class User,Strategist userClass
    class Vault,Teller,Manager,Accountant coreClass
    class DeFi,Oracle externalClass
    class RolesAuth securityClass
```

**Flow Legend:**

- 🟢 **Deposit Flow** (solid green arrows): User deposits assets and receives shares
- 🔵 **Withdrawal Flow** (dotted blue arrows): User burns shares and receives assets
- 🔴 **Strategy Execution Flow** (thick red arrows): Strategist executes vault strategies

### Core Components

1.  **BoringVault (The Safe)**

    - **Role**: The central container that holds all assets.
    - **Function**: It is a minimal contract designed to be as simple as possible to reduce attack vectors. It does not contain complex logic; instead, it delegates authority to other components.
    - **Key Feature**: It allows "managers" to perform arbitrary calls to external protocols (like swapping tokens or staking), but only if those calls are pre-approved.

2.  **Teller (The Cashier)**

    - **Role**: The user-facing interface for deposits and withdrawals.
    - **Function**: Users interact with the Teller to deposit assets into the Vault and receive share tokens (representing their ownership). When withdrawing, the Teller burns the share tokens and returns the assets.
    - **Key Feature**: It supports multiple assets and handles the minting/burning of Vault shares.

3.  **Manager (The Strategist)**

    - **Role**: The brain that executes strategies.
    - **Function**: The Manager holds the logic for what the Vault _can_ do. It uses a **Merkle Tree** to verify that every transaction it proposes (e.g., "Swap A for B on Uniswap") is explicitly allowed.
    - **Key Feature**: This "Merkle Verification" ensures that even if the Manager key is compromised, an attacker can only execute pre-approved, safe transactions, preventing them from draining the Vault.

4.  **Accountant (The Auditor)**

    - **Role**: The source of truth for value.
    - **Function**: It calculates the exchange rate (Share Price) of the Vault. It tracks the total value of assets held by the Vault and divides it by the total supply of shares.
    - **Key Feature**: It uses off-chain rate providers and on-chain validation to prevent price manipulation attacks (like flash loan attacks).

5.  **RolesAuthority (The Guard)**
    - **Role**: The permission management system.
    - **Function**: It sits on top of the Vault and strictly defines which contracts can call which functions.
    - **Key Feature**: For example, it ensures that only the **Teller** can mint/burn shares and only the **Manager** can manage assets.

### Interaction Flow

#### 1. Deposit Flow

**a. User Initiates Deposit**

- User calls `deposit(asset, amount, minimumMint)` on the **Teller** contract.
- The Teller accepts deposits in multiple approved assets (e.g., WBNB, USDT).

**b. Exchange Rate Calculation**

- The **Teller** queries the **Accountant** via `getRateInQuoteSafe(asset)` to get the current share price.
- The **Accountant** uses off-chain price feeds and applies rate-limiting logic to prevent manipulation:
  - Exchange rate changes are bounded (max % change per update).
  - Updates are time-gated (minimum delay between updates).
- The rate determines how many **Vault shares** the user receives for their deposited assets.

**c. Permission Check**

- The **RolesAuthority** verifies that the **Teller** has the `MINTER_ROLE` permission on the **BoringVault**.
- This check happens automatically when the Teller calls `enter()` on the Vault.

**d. Asset Transfer & Share Minting**

- The **Teller** transfers the user's assets to the **BoringVault** using `safeTransferFrom()`.
- The **Teller** calls `enter(from, asset, amount, to, shares)` on the **BoringVault**.
  - The Vault mints ERC20 shares to the user's address.
  - Shares are initially locked for a `shareLockPeriod` to prevent flash loan attacks.

**e. Reentrancy Protection**

- The **Teller** uses `ReentrancyGuard` to prevent attacks during the deposit process.

---

#### 2. Strategy Execution Flow

**a. Strategist Proposes Action**

- A strategist (e.g., bot or multisig) calls `manageVaultWithMerkleVerification()` on the **Manager** contract.
- The call includes:
  - `target`: The external protocol contract (e.g., Uniswap Router).
  - `data`: The encoded function call (e.g., `swap(tokenA, tokenB, amount)`).
  - `value`: ETH to send (if needed).
  - `proof`: A Merkle proof showing this action is allowed.

**b. Merkle Tree Verification**

- The **Manager** verifies the proof against the stored Merkle root.
- The Merkle tree leaf contains:
  - Target contract address.
  - Function selector (e.g., `0x12345678` for `swap()`).
  - Allowed argument addresses (e.g., which tokens can be swapped).
  - Whether native ETH transfers are allowed.
- If the proof is invalid or the action isn't in the tree, the transaction **reverts**.

**c. Argument Sanitization**

- The **Manager** calls a `DecoderAndSanitizer` contract to extract and validate sensitive arguments from the calldata.
- For example, it checks that the `to` address in a swap is the **BoringVault** itself (preventing fund theft).

**d. Permission Check**

- The **RolesAuthority** verifies that the **Manager** has the `MANAGER_ROLE` on the **BoringVault**.
- Only authorized Managers can call `manage()` on the Vault.

**e. Execution**

- The **Manager** calls `manage(target, data, value)` on the **BoringVault**.
- The **BoringVault** executes the low-level call to the external protocol:
  ```solidity
  (bool success, ) = target.call{value: value}(data);
  require(success, "Call failed");
  ```
- If the call fails, the entire transaction reverts (no partial execution).

**f. Security Guarantees**

- Even if the Manager's private key is compromised, an attacker can **only** execute pre-approved actions.
- The Merkle tree acts as a whitelist, limiting potential damage.

---

#### 3. Withdrawal Flow

**a. User Initiates Withdrawal**

- User calls `withdraw(asset, shares, minimumAssets)` on the **Teller**.
- This is typically a **permissioned** operation (requires being added to an `AtomicQueue` by admins).

**b. Share Lock Check**

- The **Teller** verifies that the user's shares are no longer locked (past the `shareLockPeriod` from deposit).
- If locked, the transaction reverts.

**c. Exchange Rate Calculation**

- Similar to deposits, the **Teller** queries the **Accountant** for the current exchange rate.
- The rate determines how many `assets` the user receives for burning their `shares`.

**d. Permission Check**

- The **RolesAuthority** verifies that the **Teller** has the `BURNER_ROLE` on the **BoringVault**.

**e. Share Burning & Asset Transfer**

- The **Teller** calls `exit(to, asset, amount, from, shares)` on the **BoringVault**.
  - The Vault burns the user's shares.
  - The Vault transfers the corresponding assets to the user.

**f. Slippage Protection**

- The user specifies `minimumAssets` in their withdrawal request.
- If the exchange rate has moved unfavorably and they would receive less than `minimumAssets`, the transaction reverts.

---

### Security Model Summary

| Layer                      | Protection Mechanism                                                         |
| :------------------------- | :--------------------------------------------------------------------------- |
| **Vault**                  | Minimal logic, delegates all complex operations to external contracts.       |
| **RolesAuthority**         | Enforces strict permissions (only Teller mints/burns, only Manager manages). |
| **Manager Merkle Tree**    | Whitelists allowed actions; even compromised keys can't drain funds.         |
| **Accountant Rate Limits** | Prevents price manipulation by bounding rate changes.                        |
| **Teller Share Locks**     | Prevents flash loan attacks by locking shares after deposit.                 |
| **Reentrancy Guards**      | Protects against reentrancy attacks during deposits/withdrawals.             |

## 📂 Project Structure

- **`src/`**: Smart contract source code.
  - **`base/`**: Core contracts (Vault, Teller, Manager, Accountant).
  - **`helper/`**: Utility contracts and libraries.
- **`script/`**: Deployment and interaction scripts.
  - `DeployBSCTestnet.s.sol`: The main deployment script for BSC Testnet.
- **`test/`**: Foundry tests.

## 🛠️ Getting Started

### Prerequisites

- [Foundry](https://book.getfoundry.sh/getting-started/installation)

### Setup

1. Clone the repository.
2. Copy `sample.env` to `.env` and add your `BNB_RPC_URL` and `PRIVATE_KEY`.
3. Run `forge install` to install dependencies.

### Build & Test

- Build: `forge build`
- Test: `forge test`

## 🚀 BSC Testnet Deployment

The following contracts have been deployed to the BSC Testnet:

| Contract           | Address                                      | Description                                |
| :----------------- | :------------------------------------------- | :----------------------------------------- |
| **BoringVault**    | `0xeebb46690ef2a4ba66f89ddf410d0a60591ecc98` | The core vault contract holding assets.    |
| **Accountant**     | `0xc8bf980403f072356c9a76f42b9b4e8c0fd09d7d` | Handles exchange rates and fees.           |
| **Teller**         | `0x70e451d45db023a996c30ca9b84d4c5d3a8fadae` | Manages user deposits and withdrawals.     |
| **Manager**        | `0x6c6a57f281cc8429213adcaeee81a9658412cc72` | Manages vault strategies via Merkle trees. |
| **RolesAuthority** | `0x9a7e999c340f7ee986ff5e60a99d38b23ffa9897` | Controls permissions and roles.            |
