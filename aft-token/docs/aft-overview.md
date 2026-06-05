# AFT — Acki Nacki Fungible Token: Overview

AFT is the fungible-token standard for [Acki Nacki](https://docs.ackinacki.com).
If you know TON jettons (TEP-74), AFT will feel familiar: it uses the same
**root + wallet** model and the same deterministic-address discovery. The
differences are all in how Acki Nacki pays for computation — SHELL as fuel,
and the `dapp_id` boundary — which AFT handles for you.

This document explains the model, the transfer flow, and the Acki Nacki
specifics. For the on-chain interfaces, read the contracts in
[`../contracts`](../contracts).

---

## 1. The model: one root, many wallets

A token is **not** a single ledger contract. It is split:

- **`AFTRoot`** — one per token. Holds token metadata (name, symbol,
  decimals, content), total supply, the admin, and the mint logic. It is the
  single source of truth and the single event emitter for the token.
- **`AFTWallet`** — one per owner. Holds exactly one owner's balance of one
  token (`_balance`) and nothing else.

A holder's wallet address is **deterministic**: it derives from
`(root, owner, walletCode)`. Anyone can compute the address of any owner's
wallet for a given token off-chain, with no lookup. This is the same
single-source-of-truth pattern TON jettons use, and it is what makes
transfers cheap: the sender already knows where the receiver's wallet will
live, whether or not it has been deployed yet.

```
                ┌───────────┐
                │  AFTRoot   │  metadata · supply · admin · events
                └─────┬─────┘
        deterministic │ (root, owner, walletCode)
        ┌─────────────┼──────────────┐
   ┌────┴────┐   ┌────┴────┐    ┌────┴────┐
   │ Wallet  │   │ Wallet  │    │ Wallet  │   one per owner
   │ (Alice) │   │ (Bob)   │    │  (...)  │   holds _balance only
   └─────────┘   └─────────┘    └─────────┘
```

## 2. Transfers: warm-first, cold-on-bounce

Every transfer (and every mint) follows one pattern:

1. **Warm attempt.** The sender wallet sends an `internalTransfer` straight to
   the receiver's deterministic address — cheap, no state init.
2. **Bounce = receiver not deployed.** If the receiver wallet has never been
   used, that address has no code, so the message **bounces** back.
3. **Cold deploy.** The sender's `onBounce` recovers the original transfer
   arguments from the bounced message body and re-fires the transfer as a
   cold-form `new AFTWallet{stateInit}` — deploying the receiver wallet and
   crediting it **atomically**, in one logical operation.

The sender doesn't need to know in advance whether the receiver exists; the
protocol discovers it and self-heals on the bounce. Wallets keep **no retry
state** — the arguments round-trip through the bounce envelope — so an owner
can fire many transfers in a row without accumulating state or stalling.

## 3. Acki Nacki specifics

### 3.1 SHELL as fuel, and the `dapp_id` boundary

On Acki Nacki, native VMSHELL attached to a message is **wiped to zero when
the message crosses a `dapp_id` boundary**. A token's contracts and the
caller (a wallet / multisig) generally live in different `dapp_id`s, so native
value cannot be relied on to fuel a token call.

AFT therefore fuels calls with **SHELL**, which survives the boundary. Each contract converts just enough SHELL to
native on entry — via `gosh.cnvrtshellq` — to pay for its own compute and the
value of its outbound messages. Callers attach SHELL as `currencies:`; they do
not have to manage native gas.

### 3.2 Ricochet refund

A transfer is funded generously up front and refunds the remainder. The
receiver wallet sends unused SHELL back to the caller through a short chain of
`onAFTExcesses` hops (split into several outbounds so no single refund exceeds
the per-message ceiling). This is the same "ricochet" excess-return idea as
TON jettons, adapted to SHELL.

### 3.3 Single-source event aggregation

Wallets do **not** emit events directly. After a wallet commits a credit it
calls back into the root (`recordTransfer`); the root validates that the call
really came from the expected wallet address and then emits the
`AFTTransferred` event **from the root address**. Mint and burn emit from the
root too.

The payoff: a complete history for a token is a single query against the
root's activity channel — no need to crawl individual wallets.

## 4. Standards mapping

AFT follows the TON token-extension proposals, with gosh-solidity-specific
deviations where Acki Nacki's execution model requires them:

| Standard | What it covers      | AFT surface                                                        |
|----------|---------------------|--------------------------------------------------------------------|
| TEP-64   | Token metadata      | name / symbol / decimals / content cell                            |
| TEP-74   | Transfer semantics  | `transfer`, `internalTransfer`, `onAFTTransfer` (`0x7362d09c`), excess refund (`0xd53276db`), burn |
| TEP-89   | Wallet discovery    | `provideWalletAddress` → `takeWalletAddress` (`0xd1735400`)        |

## 5. Deploying a token

The `AFTRoot` constructor accepts either authorisation path — pick the one
that fits your deployer:

1. **Deployer-contract path** (TON-jetton-master pattern). The root's
   `stateInit` bakes in the deploying contract's address and the constructor
   authorises only that contract. Used by wallets, multisigs, and factory
   contracts.
2. **Keypair path** (bare CLI / scripts). The `stateInit` bakes in a public
   key; a signed external message triggers the constructor.

Both are **front-run safe**: the address derives from the `stateInit`, so the
authorisation check pre-empts anyone who doesn't hold the matching credential.

## 6. Costs

Two cost regimes matter in practice:

- **Warm** — the receiver's wallet already exists. Cheap: one hop plus the
  excess refund.
- **Cold** — the receiver's wallet doesn't exist yet. Pays a one-time premium
  to deploy it; every later transfer to that peer is warm.

Measure exact figures on your target network before quoting them to users.

## 7. How AFT differs from TON jettons

| Aspect             | TON jetton                  | AFT                                            |
|--------------------|-----------------------------|------------------------------------------------|
| Fuel               | TON gas attached as value   | SHELL, converted to native just-in-time        |
| Cross-domain value | n/a                         | native VMSHELL wiped at `dapp_id` boundary; SHELL survives |
| Events             | emitted per-contract        | aggregated and emitted from the root           |
| Receiver deploy    | notify / deploy variations  | warm-first, cold-on-bounce, atomic self-heal   |

Everything else — the master/wallet split, deterministic addresses, excess
refunds, the transfer notification to the receiver — maps directly onto the
jetton mental model.

---

## Further reading

- [`../contracts`](../contracts) — the contracts and interfaces.
- TEP-74 (TON jetton standard, the semantic source):
  <https://github.com/ton-blockchain/TEPs/blob/master/text/0074-jettons-standard.md>
