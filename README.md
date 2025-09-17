# 🎓 Scholarship Payout Control

A comprehensive smart contract system for managing scholarship applications, approvals, and automated payouts on the Stacks blockchain.

## 🌟 Features

- **📋 Scholarship Management**: Create and manage multiple scholarship programs with customizable criteria
- **✍️ Application System**: Students can apply with detailed justifications
- **👥 Multi-Admin Support**: Flexible administrative roles for scholarship review
- **💰 Automated Payouts**: Secure and transparent fund disbursement
- **📊 Real-time Analytics**: Track utilization, applications, and funding status
- **🔒 Security Controls**: Emergency pause functionality and ownership transfers
- **⚡ Batch Operations**: Bulk approve applications and disburse funds efficiently

## 🚀 Quick Start

### Prerequisites
- [Clarinet](https://docs.hiro.so/stacks/clarinet) installed
- Basic understanding of Clarity smart contracts

### Installation
```bash
git clone https://github.com/kilamikan37/Scholarship-Payout-Control
cd Scholarship-Payout-Control
clarinet check
```

### Testing
```bash
npm install
npm test
```

## 📖 Usage Guide

### 🏗️ Contract Deployment

1. **Deploy the contract** to your preferred Stacks network
2. **Update block height** using `update-block-height` function
3. **Fund the contract** using `fund-contract` function

### 🎯 Creating Scholarships

```clarity
(contract-call? .scholarship-payout-control create-scholarship
  "Tech Excellence Scholarship"
  "For outstanding computer science students"
  u1000000  ;; 1000 STX
  u1000     ;; deadline block
  u10)      ;; max 10 recipients
```

### 📝 Student Applications

```clarity
(contract-call? .scholarship-payout-control apply-for-scholarship
  u1        ;; scholarship ID
  u500000   ;; requested amount (500 STX)
  "My academic achievements and financial need justification...")
```

### ✅ Admin Review Process

```clarity
;; Review single application
(contract-call? .scholarship-payout-control review-application
  u1          ;; application ID
  "approved") ;; status: "approved" or "rejected"

;; Batch approve multiple applications
(contract-call? .scholarship-payout-control batch-approve-applications
  (list u1 u2 u3 u4 u5))
```

### 💸 Fund Disbursement

```clarity
;; Disburse single scholarship
(contract-call? .scholarship-payout-control disburse-scholarship u1)

;; Bulk disburse multiple scholarships
(contract-call? .scholarship-payout-control bulk-disburse (list u1 u2 u3))
```

## 🔧 Core Functions

### 👑 Owner Functions
- `create-scholarship` - Create new scholarship programs
- `update-block-height` - Update current block reference
- `fund-contract` - Add STX to contract balance
- `withdraw-funds` - Withdraw contract funds

### 👥 Admin Functions
- `add-scholarship-admin` - Grant admin access
- `remove-scholarship-admin` - Revoke admin access
- `review-application` - Approve/reject applications
- `disburse-scholarship` - Send funds to recipients
- `update-scholarship` - Modify scholarship details
- `emergency-pause-scholarship` - Immediately pause program

### 🎓 Student Functions
- `apply-for-scholarship` - Submit application
- `cancel-application` - Cancel pending application

### 📊 Query Functions
- `get-scholarship` - Get scholarship details
- `get-application` - Get application details
- `check-scholarship-eligibility` - Check if user can apply
- `get-scholarship-stats` - Get utilization metrics
- `get-contract-stats` - Get overall contract statistics

## 📋 Data Structures

### 🏆 Scholarship
```clarity
{
  name: (string-ascii 100),
  description: (string-ascii 500),
  amount: uint,
  deadline: uint,
  max-recipients: uint,
  current-recipients: uint,
  admin: principal,
  active: bool
}
```

### 📑 Application
```clarity
{
  scholarship-id: uint,
  applicant: principal,
  amount-requested: uint,
  status: (string-ascii 20),  ;; "pending", "approved", "rejected", "disbursed", "cancelled"
  submitted-at: uint,
  reviewed-at: (optional uint),
  reviewer: (optional principal),
  justification: (string-ascii 1000)
}
```

## 🛡️ Security Features

- **Owner-only controls** for critical functions
- **Multi-signature admin** system for scholarships
- **Emergency pause** functionality
- **Input validation** on all parameters
- **Balance checks** before disbursements
- **Duplicate application** prevention

## ⚙️ Error Codes

| Code | Error | Description |
|------|-------|-------------|
| u100 | `err-owner-only` | Only contract owner can perform this action |
| u101 | `err-not-found` | Requested item does not exist |
| u102 | `err-unauthorized` | User lacks required permissions |
| u103 | `err-invalid-amount` | Amount must be greater than zero |
| u104 | `err-already-exists` | Item already exists |
| u105 | `err-insufficient-funds` | Contract balance too low |
| u106 | `err-invalid-status` | Invalid status transition |
| u107 | `err-deadline-passed` | Deadline has expired |
| u108 | `err-too-early` | Action performed too early |

## 🔄 Workflow Example

1. **🏗️ Setup**: Deploy contract and fund it
2. **📢 Create**: Admin creates scholarship program
3. **📝 Apply**: Students submit applications with justifications
4. **👀 Review**: Admins review and approve/reject applications
5. **💰 Disburse**: Approved funds are automatically sent to recipients
6. **📈 Monitor**: Track utilization and manage ongoing programs



## 📄 License

MIT License - see LICENSE file for details

---

Built with ❤️ for educational opportunity and financial accessibility
