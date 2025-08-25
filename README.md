# 🚗 Decentralized Ride Contract

A trustless ride-sharing smart contract built on Stacks blockchain that eliminates middlemen and ensures secure, automatic payments between passengers and drivers.

## 🌟 Features

- 🎯 **Direct P2P Rides** - Connect passengers and drivers without intermediaries
- 💰 **Escrow System** - Automatic STX deposit and release upon ride completion
- 📍 **GPS Verification** - Smart contract validates drop-off location accuracy
- ⭐ **Rating System** - Build reputation through transparent user ratings
- ⏰ **Auto-Expiration** - Rides expire after 24 hours if not accepted
- 🛡️ **Dispute Protection** - Cancel rides with automatic refunds
- 💸 **Platform Fees** - Configurable fee structure for sustainable operations

## 🚀 Quick Start

### Request a Ride 🙋‍♂️

```clarity
(contract-call? .decentralized-ride-contract request-ride 
  pickup-lat pickup-lon dropoff-lat dropoff-lon fare-amount)
```

### Accept a Ride 👨‍💼

```clarity
(contract-call? .decentralized-ride-contract accept-ride ride-id)
```

### Complete a Ride ✅

```clarity
(contract-call? .decentralized-ride-contract complete-ride 
  ride-id actual-dropoff-lat actual-dropoff-lon)
```

## 📋 Contract Functions

### Public Functions

| Function | Purpose | Parameters |
|----------|---------|------------|
| `request-ride` | 🎯 Create new ride request | `pickup-lat, pickup-lon, dropoff-lat, dropoff-lon, fare` |
| `accept-ride` | 🤝 Accept a ride request | `ride-id` |
| `start-ride` | 🏁 Mark ride as in progress | `ride-id` |
| `complete-ride` | ✅ Complete ride and release payment | `ride-id, actual-dropoff-lat, actual-dropoff-lon` |
| `cancel-ride` | ❌ Cancel ride with refund | `ride-id` |
| `rate-user` | ⭐ Rate passenger or driver | `user, rating` |
| `set-platform-fee` | 💰 Update platform fee rate | `new-fee-rate` |

### Read-Only Functions

| Function | Purpose | Returns |
|----------|---------|---------|
| `get-ride` | 📊 Get ride details | Ride information |
| `get-user-rating` | ⭐ Get user's average rating | Rating score |
| `get-ride-status` | 🔍 Check ride status | Status string |
| `is-ride-expired` | ⏰ Check if ride expired | Boolean |
| `get-platform-fee-rate` | 💸 Current platform fee | Fee rate |

## 🔄 Ride Flow

1. **🎯 Request**: Passenger creates ride with STX deposit
2. **🤝 Accept**: Driver accepts the ride request  
3. **🏁 Start**: Driver starts the ride
4. **✅ Complete**: Driver completes ride at destination
5. **💰 Payment**: STX automatically transferred to driver

## 💡 Usage Examples

### Create a Ride Request

```clarity
;; Request ride from (lat: 40750, lon: -73986) to (lat: 40761, lon: -73977) for 50 STX
(contract-call? .decentralized-ride-contract request-ride 
  40750 -73986 40761 -73977 u50000000)
```

### Check Ride Status

```clarity
;; Get details for ride ID 1
(contract-call? .decentralized-ride-contract get-ride u1)
```

### Rate a User

```clarity
;; Give 5-star rating to a user
(contract-call? .decentralized-ride-contract rate-user 
  'ST1HTBVD3JG9C05J7HBJTHGR0GGW7KXW28M5JS8QE u5)
```

## 🛡️ Security Features

- **Escrow Protection**: Funds held in contract until ride completion
- **Location Verification**: GPS coordinates validated within tolerance
- **Time Limits**: Automatic ride expiration prevents fund locks
- **Access Control**: Only authorized users can perform actions
- **Rating System**: Builds trust through transparent feedback

## 📊 Platform Economics

- Default platform fee: 2.5%
- Fees support network maintenance and development
- Fee rate adjustable by contract owner
- Direct payments minimize transaction costs

## 🔧 Development

### Prerequisites

- Clarinet CLI installed
- Stacks wallet for testing
- Basic Clarity knowledge

### Testing

```bash
clarinet check
clarinet test
```

### Deployment

```bash
clarinet deploy --network testnet
```

## 📄 License

MIT License - Build the future of transportation! 🌍

---

*Revolutionizing ride-sharing through blockchain technology* ⚡
