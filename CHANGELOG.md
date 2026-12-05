# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## 0.0.8-dev

### Added

- `ShxPathPayment.quoteStrictSend()`: reads the best price to send an
  exact amount of an asset and receive another, with SHx on one side,
  and returns a `ShxPathQuote` (the amount and the route) without
  sending anything
- `ShxPathPayment.sendStrictSend()`: sends an exact amount of an asset
  and delivers another along the best route. It requires an explicit
  `destinationMin`, with no default; looks up the destination and the
  route at send time; and stops with `priceLimitExceeded` before
  submitting if the best price is already below the minimum, so no fee
  is spent. It returns the transaction hash, and the destination
  defaults to the source account
- `ShxPathPayment.buildStrictSendOperation()`, for callers who assemble
  their own transactions
- `ShxPathQuote.minimumDestinationAmount()`: the minimum to accept after
  a tolerance in basis points, in exact arithmetic
- Five `ShxPaymentErrorCode` values (`invalidAssetPair`, `noPathFound`,
  `priceLimitExceeded`, `sourceNoTrustline`, `insufficientSendAsset`)
  and `ShxPaymentException.fromPathResultCodes()`
- `Asset` is re-exported from the package barrel, because it appears in
  the new signatures
- 138 unit tests, with no network: input validation and the order it is
  applied in, the classification of path result codes, the tolerance
  arithmetic, the choice of the best route from results that arrive out
  of order, and the shared helpers
- 13 integration tests, plus one skipped: quotes and conversions on
  Testnet, where SHx does not exist; read-only quotes on Mainnet; and a
  real strict send on Testnet along a route Horizon finds, with assets
  of its own
- `example/phase2/shx_path_payment_example.dart`

### Changed

- The address check, the account lookups, and the exact amount
  arithmetic that `ShxPayment` used on its own now live in internal
  helpers shared with `ShxPathPayment`. `ShxPayment` behaves the same
- README.md and README.es.md: the re-exports paragraph mentions
  `Asset`, and the Quick Start covers conversions
- `example/README.md` and the entry point comments list the new example

### Design Decisions

- Strict send only. The amount sent is exact and a minimum to receive
  protects the caller; strict receive, where the recipient gets an exact
  amount, is left for a later version
- SHx must be on exactly one side of the pair, and both assets must be
  XLM or issued assets. With neither side SHx it is not an SHx
  conversion, and with both it is a plain payment (`ShxPayment.send`)
- Quoting and sending are separate. `destinationMin` is required and has
  no default, so the price limit is always the caller's decision; the
  tolerance helper avoids doing that arithmetic with `double`
- The best route is chosen explicitly, by exact amount in stroops,
  without relying on the order in which Horizon lists the routes
- `sendStrictSend` never retries, with the same meaning of
  `outcomeUnknown` as `ShxPayment.send`. A conversion into the account's
  own balance is allowed; only the same asset on both sides is not
- The source account is not checked beforehand: a missing trustline or
  a short balance is reported by the network as `sourceNoTrustline` or
  `insufficientSendAsset`. The second is separate from `insufficientShx`
  because the asset being sent is not necessarily SHx
- Checked against the real network: Horizon answers with an empty list,
  not an error, when an asset does not exist, so a quote on Testnet
  reports `noPathFound`; and the real result codes are
  `op_too_few_offers` and `op_under_dest_min`
- The submit-and-classify block repeats the one in `ShxPayment.send`,
  because neither is run by a test with SHx yet; it is marked to be
  shared after a Mainnet pass

### Known Limitations

- A successful conversion with SHx is not verified end to end: the real
  SHx issuer only exists on Mainnet, so that test is marked `skip`. The
  trustline, the bootstrap success path, a non-zero SHx balance, the
  SHx payment, and this conversion now wait for a single pass with a
  funded Mainnet account
- The steps of `sendStrictSend` after the route lookup (the check of the
  minimum, building along the route, signing, submitting) are not run by
  a test with SHx. The same SDK calls are verified on Testnet with
  assets of its own
- The `outcomeUnknown` path is not tested, here or in `ShxPayment.send`
- No strict receive, no memo, and only classic `G` destinations
- The examples cannot run with `dart run`; they are meant to be copied
  into a Flutter app

### Status

Phase 2 in progress. Identity, Testnet/Mainnet funding, SHx trustline,
balance queries, one-call bootstrap, SHx payments, and strict send path
payments are implemented. Not ready for production use.  
Next: Phase 2 closing audit (`0.1.0-dev`).  

## 0.0.7-dev

### Added

- `ShxPayment.send()`: sends SHx from a `shxReady` account to another
  account, with an optional text memo, and returns the transaction
  hash. It validates the input, confirms that the destination exists
  and holds the SHx trustline before spending a fee, signs, and
  submits once
- `ShxPayment.maxMemoBytes`: the 28-byte limit of a text memo
- `ShxPaymentException` and `ShxPaymentErrorCode` (12 codes): typed
  payment failures, following the `EscrowException` pattern. Five are
  raised before any network call (`invalidAmount`,
  `invalidDestination`, `invalidMemo`, `sameAccount`,
  `sourceNotReady`); the rest map the Stellar result codes
  (`destinationNotFound`, `destinationNoTrustline`, `insufficientShx`,
  `insufficientXlmForFee`, `destinationLimitReached`, `rejected`) and
  the case of no definitive answer (`outcomeUnknown`)
- `ShxPaymentException.fromResultCodes()`: classifies a failed
  submission from its Horizon result codes, for callers who build
  their own payment transactions
- 66 unit tests, with no network: the input validation of `send()`,
  the classification of result codes, and a check that the SDK's text
  memo agrees with the 28-byte UTF-8 limit
- 12 Testnet integration tests, plus one skipped: destination not
  found, destination without trustline (and no transaction sent),
  amounts and memos at their limits, and the locally computed
  transaction hash against the one Horizon reports
- `example/phase2/shx_payment_example.dart`

### Changed

- `lib/src/asset/shx_asset.dart` now imports `ShxAccount`;
  `lib/src/core/stronghold_exception.dart` holds the payment
  exceptions
- `example/README.md` and the entry point comments list the payment
  example

### Design Decisions

- `send()` never retries. Stellar's own error-handling guide warns
  that resubmitting after `tx_bad_seq` can pay twice, and a lost
  response can hide a payment that went through. Any exception thrown
  before submitting means nothing was sent; only `outcomeUnknown`
  means it may have been applied, and it carries the transaction hash
  so the caller can look it up. A failure reported without result
  codes counts as `outcomeUnknown`, not as a rejection
- The transaction hash is computed locally before submitting and is
  returned on success; it matches the hash Horizon reports
- The destination is looked up before sending, so a missing account or
  trustline costs no fee. The lookup is not atomic with the
  submission: the network remains the final authority
- Amounts are parsed exactly into stroops with `BigInt`, not with
  `double`: plain decimals with up to 7 decimals, above zero, at most
  922337203685.4775807
- Only classic `G` addresses are accepted as destinations. Muxed (`M`)
  and contract (`C`) addresses are rejected: a classic payment cannot
  go to a contract, and sending SHx to one needs a Soroban call
- The memo limit is measured in UTF-8 bytes, not characters
- No error for an unauthorized source or destination: the SHx issuer
  has `auth_required` off and `auth_immutable` on, so authorization
  cannot be the reason a payment fails
- `tx_insufficient_balance` is its own code (`insufficientXlmForFee`):
  an account holding exactly its minimum XLM cannot pay even the fee,
  the reason `bootstrapForShx()` asks for headroom above the minimum

### Known Limitations

- A successful SHx payment is not verified end to end: the real SHx
  issuer only exists on Mainnet, so that test is marked `skip`. Taken
  together with the trustline, the bootstrap success path, and a
  non-zero SHx balance, four behaviors now wait for a single pass with
  a funded Mainnet account
- The line of `send()` that attaches the memo is not exercised by a
  test; the SDK calls it makes are
- Payments to muxed or contract addresses are not supported
- The examples cannot run with `dart run`; they are meant to be
  copied into a Flutter app

### Status

Phase 2 in progress. Identity, Testnet/Mainnet funding, SHx
trustline, balance queries, one-call bootstrap, and SHx payments are
implemented. Not ready for production use.  
Next: SHx path payment (`0.0.8-dev`).  

## 0.0.6-dev

### Added

- `ShxWallet.bootstrapForShx()`: takes a pending `ShxAccount` to
  `shxReady` in one atomic transaction (create and fund the account,
  then open its SHx trustline), signed by both the funding source and
  the new account
- `ShxWallet.minimumBootstrapBalance`: the minimum starting balance
  (1.5 XLM) for an account that will hold SHx
- The package barrel now re-exports `KeyPair`, `Network`, and
  `StellarSDK` from `stellar_flutter_sdk`, the types callers pass to
  the main methods
- Unit tests for the input validation of `bootstrapForShx()` (11
  tests, no network)
- 3 tests that import only this package's barrel and fail if one of
  the re-exports is removed
- Testnet integration test showing that a failed bootstrap leaves no
  account behind
- `example/phase2/shx_bootstrap_example.dart` and `example/README.md`

### Changed

- Every file under `example/` now states that it is illustrative and
  cannot be run with `dart run` (see Known Limitations)
- `example/stronghold_flutter_sdk_example.dart` is documentation
  comments only; it no longer imports or calls the phase examples
- README.md and README.es.md: new Requirements section (Flutter-only,
  not usable from pure Dart, what the package re-exports), Quick Start
  covers `bootstrapForShx()`, and the first snippet is a named
  function instead of `main()`
- README install block: `flutter pub get` is now marked as `bash`,
  not `yaml`

### Fixed

- Examples under `example/phase2/` used `KeyPair`, `StellarSDK`, or
  `Network` without importing them; those types now come from this
  package's barrel
- `shxTruslineExample` renamed to `shxTrustlineExample`
- Stale text in the example headers: a reference to a docs-sdk page
  that had been merged into `shx-trustline`, and a "coming in
  0.0.4-dev" note for a feature that already shipped

### Design Decisions

- One atomic transaction instead of chaining `createAndFund()` and
  `establishShxTrustline()`: the two steps both happen or neither
  does, so there is no half-onboarded account on the network. The
  funding source is the transaction source, so it also pays the fee
- Both secrets must sign in the same place. When the keys live on
  different devices (for example, a backend funds and a phone owns the
  account), `createAndFund()` and `establishShxTrustline()` remain the
  right tools; `bootstrapForShx()` is the convenience for callers who
  hold both keys
- `startingBalance` is required and validated against
  `minimumBootstrapBalance` before any network call: two base reserves
  plus one for the trustline, at the current base reserve of 0.5 XLM.
  There is no default, so the caller chooses the headroom above the
  minimum. The minimum is a constant, not a Horizon read; the network
  remains the final authority and rejects an underfunded account
- The account must be `pending`; any other status fails early with a
  clear message
- Only `KeyPair`, `Network`, and `StellarSDK` are re-exported
  (`export ... show`), not the whole of `stellar_flutter_sdk`: they
  already appear in the signatures of this package's public methods,
  and a caller should not need a second dependency to call them. The
  cost is a possible name clash with another package that defines its
  own `KeyPair`, solved with `hide` or an import prefix

### Known Limitations

- The success path (a Mainnet account ending `shxReady`) is not yet
  verified end to end: the real SHx issuer only exists on Mainnet, so
  that test is marked `skip` pending a funded Mainnet test account.
  The failure path is verified on Testnet: both signatures are
  accepted (the network reaches the trustline and fails with
  `op_no_issuer`, not `tx_bad_auth`) and the account creation is
  rolled back
- This package is Flutter-only by inheritance: `stellar_flutter_sdk`
  depends on Flutter, so it cannot be used from pure Dart, and the
  examples cannot run with `dart run`. They are meant to be copied
  into a Flutter app

### Status

Phase 2 in progress. Identity, Testnet/Mainnet funding, SHx
trustline, balance queries, and one-call bootstrap are implemented.
Next: SHx payment integration (`0.0.7-dev`). 

## 0.0.5-dev

### Added

- `ShxBalance.getXlmBalance()`: reads an account's native XLM balance
  from Horizon
- `ShxBalance.getShxBalance()`: reads an account's SHx balance,
  matching on asset code and issuer together, not code alone

### Design Decisions

- `ShxBalance` is a separate class from `ShxWallet`, matching the
  existing `ShxTrustline`/`ShxPayment` split: reading account state
  and changing its lifecycle are different responsibilities
- `getShxBalance()` returns `'0'` rather than throwing when no SHx
  trustline exists, since that is a normal pre-`shxReady` state, not
  an error condition
- The non-zero SHx balance path cannot be verified on Testnet, same
  limitation as `establishShxTrustline()` (the real SHx issuer only
  exists on Mainnet); covered by a `skip`-marked integration test
  pending a funded Mainnet test account

### Status

Phase 2 in progress. Identity, Testnet/Mainnet funding, SHx
trustline, and balance queries are implemented and verified.
Next: `bootstrapForShx()` (chaining create + fund + trustline), or
payment integration.

## 0.0.4-dev

### Added

- `ShxWallet.establishShxTrustline()`: opens a trustline toward the
  real SHx issuer, completing the `funded` -> `shxReady` transition
- `test/src/asset/shx_asset_test.dart`: unit tests verifying
  `ShxTrustline` builds the correct asset, issuer, and limits

### Design Decisions

- `establishShxTrustline()` is self-authorized by the account being
  upgraded (no separate funding source parameter), unlike
  `createAndFund()`, since the account pays for its own trustline
  reserve out of its existing balance
- The real SHx issuer only exists on Mainnet; any operation
  referencing it fails on Testnet with `op_no_issuer`. This is the
  first method in the SDK that cannot be end-to-end tested on
  Testnet, since every prior method only touched asset-agnostic
  native XLM. Full integration testing is deferred until a funded
  Mainnet test account is available; unit tests cover operation
  construction in the meantime

### Status

Phase 2 in progress. Identity, Testnet/Mainnet funding, and SHx
trustline are implemented and verified.  
Next: balance queries (`getXlmBalance`, `getShxBalance`) or payment
integration.  

## 0.0.3-dev

### Added

- `ShxAccount`, `ShxAccountStatus`: domain model tracking an account
  through its onboarding lifecycle (pending, funded, shxReady)
- `ShxWallet.generate()`, `ShxWallet.createPending()`: keypair
  generation, no network call
- `ShxWallet.fundOnTestnet()`: funds an account via Friendbot
- `ShxWallet.createAndFund()`: creates and funds an account on
  Mainnet (or any network reachable via a caller-supplied
  `StellarSDK`), using a caller-supplied funding source `KeyPair`
- Integration test tagging (`@Tags(['integration'])`) and
  `scripts/test_integration.ps1`, so real-network tests run
  separately from the fast pre-commit gate

### Design Decisions

- `sdk` and `network` are passed as explicit separate parameters in
  `createAndFund()` rather than derived from one another, matching
  the idiomatic pattern used in Soneso's own official example app
- The Mainnet funding source `KeyPair` is a caller-supplied
  parameter; the SDK does not manage or assume any financing plan
- Tests that touch real networks live in separate
  `_integration_test.dart` files, excluded from the default
  `flutter test` run in the pre-commit gate

### Status

Phase 2 in progress. Identity, Testnet funding, and Mainnet
create+fund are implemented and verified (unit and integration tests
passing).  
Next: SHx trustline integration into the `ShxAccount` lifecycle
(`funded` -> `shxReady`).

## 0.0.1-dev

Phase 1 in progress: architecture scaffold complete, escrow contract
client and governance voting builders implemented against a verified
on-chain spec.

### Added

- `StrongholdConstants`: SHx asset code/issuer, SAC contract ID, escrow
contract ID, all verified via `stellar contract inspect` against Mainnet
- `StrongholdEndpoints`: Horizon/Soroban RPC URLs for Testnet; no default
Mainnet Soroban RPC provided, Stellar has no official public one
- `ShxAsset`, `ShxTrustline`, `ShxPayment`: trustline and payment
operation builders for the SHx asset
- `ShxVote`, `ShxGovernance`: `ManageData`-based governance voting
(cast + clear operations), per the official SHx Governance Rules
- `ShxEscrowClient`: client for Stronghold's 60B SHx / 5-year escrow
Soroban contract; `lock`, `unlock`, `extendTtl`, and `getEscrow` (direct
storage read via `DataKey::Escrow(Address)`)
- `EscrowException`, `EscrowErrorCode`: typed error mapping from the
contract's on-chain `Errors` enum
- `scripts/pre_commit.ps1`: format + analyze + test quality gate
- `.github/workflows/ci.yml`: same gate running on every push/PR

### Design Decisions

- Depends on `stellar_flutter_sdk` as a normal pub.dev package instead
of forking it. SHx has no chain of its own, so there is nothing to
fork; forking the base SDK would only duplicate maintenance already
funded by the Stellar Public Goods Program
- The documented "SHx Soroban Contract ID" in Stronghold's own
governance docs turned out to be the auto-generated Stellar Asset
Contract (SAC, standard SEP-41 interface), not custom governance
logic, confirmed by inspecting it live on Mainnet, not by reading
documentation. Governance in this SDK is implemented via classic
`ManageData` operations instead, matching what is actually documented
and used by Stronghold's own voting tool
- Escrow contract bindings are built directly from the on-chain spec
(`stellar contract inspect`), since the contract's source code is not
publicly available for verification

### Known Limitations

- Escrow storage durability (`PERSISTENT` vs `TEMPORARY`) is assumed,
not yet confirmed against a live Testnet read
- Escrow error extraction from a failed transaction currently uses
string matching on the exception message; needs to be replaced with
structured extraction once a real failing call has been observed
- Path payment support (SHx cross-asset conversion) not yet implemented

### Status

Phase 1 in progress. No network interaction tested yet.  
Not ready for production use.  
Next: close out remaining Phase 1 tasks.
