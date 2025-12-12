# Yield-Streaming Escrow (Unique DeFi Protocol MVP)

A **yield-boosted streaming payment protocol**:

- A sender deposits funds once.
- Funds are deposited into an **ERC4626 yield vault** (Aave/Yearn-like).
- The recipient claims **vested vault shares** over time.
  - This makes the stream **naturally yield-boosted**: as the vault grows, later claims pay out more.
- Optional cancellation returns **unvested** value to the sender, while preserving the recipient’s vested portion.

## Why this is "unique"

Most stream protocols stream raw tokens (no yield), or require off-chain routing for yield strategies.
This protocol streams **ERC4626 shares** so yield is a first-class property of the stream.

## Core contracts

- `contracts/YieldStreamingEscrow.sol`: main protocol (create stream, claim, cancel)
- `contracts/MockYieldVault.sol`: ERC4626 vault used for local simulation
- `contracts/MockERC20.sol`: mintable token for tests/demo

## Run locally

```bash
pnpm install
pnpm test
pnpm demo
```
