# 🏦 Bitcoin Collateralized Lending

A decentralized lending protocol that enables users to borrow STX tokens using Bitcoin as collateral. Built on the Stacks blockchain with Clarity smart contracts.

## 🚀 Features

- 💰 **Collateralized Loans**: Borrow STX using Bitcoin as collateral
- 🔒 **Secure Escrow**: Bitcoin held safely in escrow during loan period  
- 📊 **Health Monitoring**: Real-time loan health ratio tracking
- ⚡ **Liquidation Protection**: Automatic liquidation when collateral falls below threshold
- 🏛️ **Lending Pool**: Community-funded lending pool for loan distribution

## 📋 Contract Overview

### Key Parameters
- **Collateral Ratio**: 150% (borrowers must provide 1.5x collateral value)
- **Liquidation Threshold**: 120% (loans liquidated below this ratio)
- **Interest Rate**: 5% of loan amount
- **Loan Duration**: 144 blocks (~24 hours)

## 🛠️ Usage Instructions

### For Lenders

#### Deposit to Pool
```clarity
(contract-call? .btc-lending deposit-to-pool u1000000)
```

#### Withdraw from Pool (Owner Only)
```clarity
(contract-call? .btc-lending withdraw-from-pool u500000)
```

### For Borrowers

#### Create Loan Request
```clarity
(contract-call? .btc-lending create-loan u100000 u10000000 0x1234...)
```
- `u100000`: BTC collateral amount (in satoshis)
- `u10000000`: Requested STX loan amount (in microSTX)
- `0x1234...`: Bitcoin transaction ID proving collateral deposit

#### Make Payment
```clarity
(contract-call? .btc-lending make-payment u1 u5000000)
```
- `u1`: Loan ID
- `u5000000`: Payment amount in microSTX

### For Contract Owner

#### Approve Loan
```clarity
(contract-call? .btc-lending approve-loan u1)
```

#### Liquidate Overdue/Undercollateralized Loan
```clarity
(contract-call? .btc-lending liquidate-loan u1)
```

## 📖 Read-Only Functions

### Get Loan Details
```clarity
(contract-call? .btc-lending get-loan u1)
```

### Check User's Loans
```clarity
(contract-call? .btc-lending get-user-loans 'SP1234...)
```

### Calculate Loan Status
```clarity
(contract-call? .btc-lending calculate-loan-status u1)
```

### Check Pool Balance
```clarity
(contract-call? .btc-lending get-pool-balance)
```

### Calculate Required Collateral
```clarity
(contract-call? .btc-lending get-required-collateral u10000000)
```

## 🔄 Loan Lifecycle

1. **📝 Create**: Borrower creates loan request with BTC collateral
2. **✅ Approve**: Contract owner verifies BTC deposit and approves loan
3. **💸 Active**: STX tokens transferred to borrower, loan becomes active
4. **💰 Repay**: Borrower makes payments toward principal + interest
5. **🎉 Complete**: Full repayment releases BTC collateral back to borrower

## ⚠️ Risk Management

- **Liquidation**: Loans are liquidated if collateral ratio drops below 120%
- **Time Limits**: Loans must be repaid within 144 blocks
- **Health Monitoring**: Track your loan's health ratio to avoid liquidation

## 🏗️ Development

### Prerequisites
- Clarinet CLI installed
- Stacks wallet for testing

### Testing
```bash
clarinet test
```

### Deploy
```bash
clarinet deploy
```

## 📊 Error Codes

- `u100`: Unauthorized access
- `u101`: Loan not found  
- `u102`: Insufficient collateral
- `u103`: Loan already exists
- `u104`: Loan not active
- `u105`: Payment failed
- `u106`: Insufficient pool balance
- `u107`: Loan overdue
- `u108`: Invalid amount
- `u109`: Transfer failed

## 🤝 Contributing

Feel free to submit issues and enhancement requests!

## 📄 License

MIT License - feel free to use this code for your own projects.
```

**Git Commit Message:**
```
feat: implement Bitcoin collateralized lending MVP with escrow and liquidation
```

**GitHub Pull Request Title:**
```
🏦 Add Bitcoin Collateralized Lending Smart Contract MVP
```

**GitHub Pull Request Description:**
```
## Summary
Implements a complete Bitcoin collateralized lending protocol allowing users to borrow STX tokens using Bitcoin as collateral.

## What's Added
- ✅ Core lending contract with collateral
