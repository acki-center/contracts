# Acki Center — Acki Smart Wallet

Public reference contracts for the **Acki Smart Wallet**, a single-owner user
wallet for [Acki Nacki](https://docs.ackinacki.com) with a pluggable extension
framework.

The Acki Nacki core wallet runs inside the team's system `dapp_id` and barely
interacts with external contracts, so third-party apps can't integrate with it.
This wallet brings the proven TVM/TON wallet model — owner-signed externals with
`seqno` + expiry, a v5-style extension framework — to Acki Nacki's SHELL fuel
and multi-currency (ECC) model, as an open base any app can build on.

## What's here

```
contracts/
├── AckiSmartWallet.sol    single-owner wallet: owner-signed externals,
│                          multi-currency outbound, extension hooks,
│                          key rotation, code upgrade, SHELL self-fuel
├── extensions/            pluggable capabilities (recovery, spending limit,
│                          sponsor, subscription) on a shared ExtensionBase
├── interfaces/            IAckiSmartWallet
└── modifiers/             shared fuel constants + error codes
```

## Model

One wallet, one owner public key. The on-chain address is deterministically
derived from the pubkey, so the wallet can receive funds before it is deployed.
Owner-signed externals (`sendMessages`, `addExtension`, `removeExtension`,
`disableSignatureAuth`, `upgradeCode`) are gated by signature-auth + matching
`pubkey` + monotonic `seqno`, with a hard 15-minute `expireAt` horizon that
kills "sign now, broadcast later" replays.

Beyond the owner key, capability is delegated through **extensions**. Each
registered extension carries a `uint8` permission bitmap
(`EXECUTE_ACTIONS` / `DISABLE_SIG_AUTH` / `ENABLE_SIG_AUTH` / `UPGRADE_CODE`)
and may act only within its granted bits. Recovery, spending limits, gasless
sponsorship and subscriptions are all extensions — not forks of the wallet.

## Acki Nacki specifics

- **SHELL fuel, self-deploying.** A wallet funded entirely in SHELL converts
  just enough to native on demand via `gosh.cnvrtshellq`, so it can self-deploy
  and operate with no external native top-up. The owner can
  `refuel(seqno, shellAmount)` if native runs low.
- **Multi-currency outbound.** One `OutboundAction` can carry SHELL (via the
  dedicated `shellAmount` slot) plus any other ECC (NACKL, USDC, ...) in
  `extraCurrencies`, delivered atomically. SHELL must travel via `shellAmount`,
  never the generic map — that slot sizes the fuel conversion.
- **Per-currency activity events.** The wallet emits one `Sent` event per
  non-zero currency on `extern:(872 + currency_id)` (SHELL on `extern:874`), so
  a frontend pulls per-currency history with one dst-exact-match indexer query —
  no client-side filter. Lifecycle events (code upgrade, key rotation, extension
  add/remove, sig-auth flips) emit on `extern:870`.

## Extensions

| Extension                  | Purpose                                                       |
|----------------------------|---------------------------------------------------------------|
| `ExtensionBase`            | Shared base: single-wallet binding and common lifecycle       |
| `AccountRecoveryExtension` | Atomic `recover(newPublicKey)`, gated by a separate recovery key |
| `SpendingLimitExtension`   | Caps spend per rolling time window, on top of signed auth      |
| `SponsorExtension`         | Gasless relay — pays a user's SHELL fuel so an AFT-only wallet can transact |
| `SubscriptionExtension`    | Recurring fixed AFT charge to a merchant every period          |

## Safety rails

- Signed-external replay window capped at 15 minutes (`MAX_EXPIRE_HORIZON`).
- Up to 32 registered extensions (`MAX_EXTENSIONS`); unknown permission bits are
  rejected at `addExtension`.
- Anti-brick: disabling the owner key refuses to land unless a recovery-capable
  extension is registered, so the wallet can never lock itself out permanently.
- Outbound `c5` fanout (1 transfer + 1 emit per non-zero currency, summed across
  a batch) is validated against TVM's 255 cap at compute phase
  (`ERR_C5_BUDGET`) — a guaranteed-to-fail batch reverts cheaply, before
  `tvm.accept`.

## License

MIT.
