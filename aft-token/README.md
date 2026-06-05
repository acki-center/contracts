# Acki Center — AFT (Acki Nacki Fungible Token)

Public reference contracts and documentation for **AFT**, the fungible-token
standard for [Acki Nacki](https://docs.ackinacki.com).

AFT is a TEP-74-style token — the same master/wallet model as TON jettons —
adapted to Acki Nacki's SHELL fuel model and `dapp_id` boundary behaviour.

## What's here

```
contracts/
├── AFTRoot.sol            per-token root: mint, burn intake, admin,
│                          wallet discovery, activity-event aggregation
├── AFTWallet.sol          per-owner balance holder: transfer, burn,
│                          internalTransfer
├── interfaces/            TEP-74 / TEP-89 interfaces
└── modifiers/             shared fuel constants, errors, event schema
docs/
└── aft-overview.md        architecture and how it works
```

## Model (TON jetton analog)

One `AFTRoot` per token, one `AFTWallet` per owner. Wallet addresses are
**deterministic** from `(root, owner, walletCode)` — the same
single-source-of-truth pattern as TON jettons, so any party can compute a
holder's wallet address without a lookup.

Token activity (mint / transfer / burn) is aggregated and emitted from the
single root address, so a full token history is one indexer query.

## Acki Nacki specifics

- **SHELL fuel.** Calls carry SHELL as fuel; each contract converts just
  enough to native just-in-time via `gosh.cnvrtshellq`. Native is wiped
  across `dapp_id` boundaries, so SHELL is the fuel that survives a
  cross-boundary call.
- **Warm / cold transfer.** A transfer optimistically attempts a warm
  `internalTransfer` to the peer's deterministic address. If the peer wallet
  isn't deployed yet, the message bounces and the sender re-fires a cold-form
  deploy of the peer wallet atomically — no separate "is the wallet deployed?"
  round-trip.
- **Ricochet refund.** Unused SHELL is refunded to the caller through
  `onAFTExcesses` hops, TON-jetton style.

## Cost

Callers attach SHELL as fuel; unused SHELL is refunded.

A **warm** transfer (the receiver's wallet already exists) is cheap. A **cold**
transfer pays a one-time premium to deploy the receiver's wallet; every transfer
to that peer afterwards is warm. Measure exact figures on your target network
before quoting users.

## Standards

| TEP    | Area                | In AFT                                        |
|--------|---------------------|-----------------------------------------------|
| TEP-64 | Token metadata      | name / symbol / decimals / content            |
| TEP-74 | Transfer semantics  | `transfer`, `internalTransfer`, `onAFTTransfer`, excess refund, burn |
| TEP-89 | Wallet discovery    | `provideWalletAddress` → `takeWalletAddress`  |

See [`docs/aft-overview.md`](docs/aft-overview.md) for the full walkthrough.

## License

MIT.
