# Automated Market Maker for Stablecoins

A comprehensive decentralized automated market maker (AMM) system specifically designed for stablecoin trading, built on the Stacks blockchain using Clarity smart contracts.

## Overview

This project implements an AMM system tailored for stablecoin pairs, featuring price stability mechanisms and efficient liquidity management. The system consists of two core smart contracts that work together to maintain stable prices and provide seamless trading experiences.

## Architecture

### Core Components

1. **AMM Pool Contract** (`amm-pool.clar`)
   - Manages liquidity pools for stablecoin pairs
   - Handles token swaps with minimal slippage
   - Implements fee collection mechanism
   - Provides liquidity provider rewards

2. **Price Stabilizer Contract** (`price-stabilizer.clar`)
   - Monitors price deviations from peg
   - Implements price correction mechanisms
   - Manages stability fund operations
   - Triggers rebalancing when needed

## Features

- **Low Slippage Trading**: Optimized for stablecoin pairs with minimal price impact
- **Price Stability**: Built-in mechanisms to maintain pegs to target values
- **Liquidity Incentives**: Reward system for liquidity providers
- **Fee Management**: Configurable trading fees with revenue sharing
- **Emergency Controls**: Pause/unpause functionality for security
- **Transparent Operations**: All transactions and balances are on-chain

## Smart Contract APIs

### AMM Pool Contract

#### Core Functions
- `add-liquidity`: Add tokens to liquidity pool
- `remove-liquidity`: Remove tokens from liquidity pool
- `swap-tokens`: Exchange one stablecoin for another
- `get-pool-info`: Retrieve current pool state
- `get-user-balance`: Check user's liquidity position

#### Admin Functions
- `set-fee-rate`: Update trading fee percentage
- `pause-pool`: Emergency pause trading
- `unpause-pool`: Resume trading operations

### Price Stabilizer Contract

#### Core Functions
- `check-price-deviation`: Monitor current price vs target
- `trigger-rebalance`: Initiate price correction
- `get-stability-metrics`: Retrieve stability statistics
- `deposit-stability-fund`: Add funds to stability reserve

#### Admin Functions
- `set-price-tolerance`: Configure acceptable price range
- `withdraw-fees`: Collect accumulated fees
- `emergency-stop`: Halt all stabilizer operations

## Getting Started

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) - Stacks smart contract development tool
- [Node.js](https://nodejs.org/) - JavaScript runtime
- [Git](https://git-scm.com/) - Version control

### Installation

1. Clone the repository:
```bash
git clone https://github.com/alexanderpaul1/automated-market-maker-for-stablecoins.git
cd automated-market-maker-for-stablecoins
```

2. Install dependencies:
```bash
npm install
```

3. Verify contract syntax:
```bash
clarinet check
```

### Testing

Run the test suite:
```bash
clarinet test
```

Run specific test files:
```bash
clarinet test --filter amm-pool
clarinet test --filter price-stabilizer
```

### Deployment

1. Configure network settings in `settings/Devnet.toml`
2. Deploy to devnet:
```bash
clarinet integrate
```

3. Deploy to testnet:
```bash
clarinet deploy --testnet
```

## Configuration

### Network Settings
- **Devnet**: Local development environment
- **Testnet**: Stacks testnet for testing
- **Mainnet**: Production deployment

### Contract Parameters
- **Trading Fee**: 0.3% (configurable)
- **Price Tolerance**: ±0.5% from peg
- **Min Liquidity**: 1000 tokens
- **Rebalance Threshold**: 1% price deviation

## Security Considerations

- All contracts include access controls
- Emergency pause functionality available
- Price oracle validation implemented
- Slippage protection for users
- Regular security audits recommended

## Contributing

1. Fork the repository
2. Create a feature branch
3. Make your changes
4. Add tests for new functionality
5. Ensure all tests pass
6. Submit a pull request

## License

This project is licensed under the MIT License - see the LICENSE file for details.

## Support

For questions, issues, or contributions:
- Open an issue on GitHub
- Join our community Discord
- Check the documentation wiki

## Roadmap

- [ ] Multi-collateral stablecoin support
- [ ] Cross-chain bridge integration
- [ ] Advanced yield farming features
- [ ] Governance token implementation
- [ ] Mobile app interface

---

Built with ❤️ on Stacks blockchain
