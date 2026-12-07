## Unreleased

- Tooling: Flutter 3.50.2 / Dart 3.14.2 for development and CI (`.tool-versions`); the minimum Dart SDK constraint is unchanged

## 0.10.1

- `enforceLedgerKeyOrder: false` now skips every check that exists only because the Ledger rebuilds the body canonically, not only the canonical map key order: proposal procedures, mixed set tag (258) encodings, body keys and integer map keys out of ascending order, and indefinite-length lists, maps, byte strings and text strings. Keystone signs the given bytes as they are and only needs the request for its witness paths, so these checks refused dApp transactions it could sign. With mixed set tags, the request's `tagCborSets` is `true`. Checks that keep the witness paths correct still run. The default (`true`) is unchanged: the same checks, errors and messages
- Allows `ledger_cardano_plus` 0.7.x, which maps status 0x6901 to `DeviceBusyException`. Nothing here uses the response-code exceptions
- With `enforceLedgerKeyOrder: false`, an inline datum that is not plain definite bytes (the usual tag 24 wrapped encoding) no longer throws `UnimplementedError`: it is passed on opaque, as its raw CBOR encoding, since no witness path depends on it. The Ledger path still throws `UnimplementedError` for it

## 0.10.0

- The transaction mapper refuses CBOR map keys out of canonical order before anything is sent to the device, with the new `NonCanonicalKeyOrderError` (a `NotSupportedError`). The rule is the Ledger Cardano app's: shorter encoded keys first, equal lengths in ascending bytewise order, no duplicates. The device enforces it on policy ids and asset names (outputs and mint), withdrawals and voting procedures, and refused such transactions partway through the review with status 0x6B3B ("CBOR canonical order"); this mostly hits dApp-built minting transactions. Reordering the keys would change the transaction id, so the transaction has to be rebuilt by whoever made it
- `toLedgerSigningRequest` takes `enforceLedgerKeyOrder` (default `true`). Signers that sign the given bytes as they are, such as Keystone, pass `false` to skip this check. The existing checks (ascending body and output keys, definite lengths) are unchanged and still run either way

## 0.9.0

- [Breaking] Updated `cardano_flutter_sdk` to ^6.0.0, which pins `cardano_dart_types` 4.0.1 (and cbor ^6.5.3). Consumers take that `cardano_dart_types` version, with its breaking changes; see the [cardano_flutter_sdk 6.0.0 changelog](https://pub.dev/packages/cardano_flutter_sdk/changelog#600):
  - Parsing a transaction refuses a body key it does not read (`TransactionBodyUnknownKeyException`, a `TransactionBodyParseException`), such as the Dijkstra era's keys 23 to 27, and a post-Alonzo output key other than 0 to 3 or a tagged one (`TransactionOutputUnknownKeyException`, a `TransactionOutputParseException`). Such a transaction can't be parsed, so it never reaches the Ledger mapping; before, the unread key was left out of the parsed body that was mapped and summarised, while the witnesses signed the original bytes
  - `CardanoTransaction.isValidDi` is now `bool?`, null for a transaction without the isValid flag (`[body, witnessSet, auxiliaryData]`, the Dijkstra submission format), which now parses. Code reading it as a `bool` has to handle null. This package does not read it, so its API and the APDU mapping are unchanged
- Tooling: Flutter 3.50.1 (still Dart 3.14.0) for development and CI; the minimum Dart SDK constraint is unchanged
- CI: the PR workflow fails on unformatted Dart code (`dart format --set-exit-if-changed`); the code already passed, so nothing was reformatted

## 0.8.0

- Updated `ledger_cardano_plus` to ^0.6.3, which requires `ledger_flutter_plus` ^2.0.0 and so `universal_ble` 3. The interop API and the APDU mapping are unchanged (`ledger_cardano_plus` 0.6.3 has the same `lib/` as 0.6.2), but apps that use `universal_ble` directly get its 3.0.0 breaking changes; see the [ledger_flutter_plus 2.0.0 changelog](https://pub.dev/packages/ledger_flutter_plus/changelog#200)
- Updated `cardano_flutter_sdk` to ^5.5.0 (`cardano_dart_types` 3.3.0), the versions this release is tested against
- Toolchain: Flutter 3.50.0 (Dart 3.14.0) for development and CI; the minimum Dart SDK constraint is unchanged
- Fixed the package description, which described a data models package instead of the SDK to Ledger mapping

## 0.7.0

- [Breaking] Updated `cardano_flutter_sdk` dependency to ^5.2.0 (`cardano_dart_types` 3.1.2)
- Adapted the voting procedures mapper to the new `VotingProcedures.voting` shape (each voter's votes paired with their CBOR length type)
- The transaction mapper fails closed on bodies Ledger can't reproduce, instead of letting the device sign a different body than the one submitted:
  - Proposal procedures (body key 20) throw `NotSupportedError`; they have no Ledger representation and were silently dropped
  - The body's metadata hash (key 7) is forwarded verbatim instead of being recomputed from the attached auxiliary data
  - The CBOR set tag (258) flag is derived from inputs, collateral, reference inputs, certificates and required signers; mixed encodings throw `NotSupportedError`
  - Bodies the device would re-encode differently throw `NotSupportedError` upfront: body or output map keys out of ascending order (`CardanoTransaction.hasAscendingBodyKeyOrder`), and indefinite-length CBOR lists, maps, byte strings or text strings anywhere in the body (`cardano_dart_types` 3.1 keeps the original encoding)
- [Breaking] Removed `cip08SignHashThreshold`. By default a message is hashed only when it does not fit the device's first chunk unhashed: 198 bytes when displayable as text, 99 bytes otherwise (`ledger_cardano_plus` limits). Plain-text messages between 50 and 198 bytes are no longer hashed by default; pass `shouldHashPayload` to force either behaviour
- Message signing for a base address requires a key/key header and the wallet's own stake key; a base address with a foreign stake credential or a script stake part throws `SigningAddressNotFoundException` instead of being signed as the wallet's base address
- CIP-129 constitutional committee hot and cold ids resolve to the wallet's CC keys; they were checked only against the DRep credential and reported as not found. The id's header is now validated: the key type must match the wallet key found behind it (`SigningAddressNotFoundException` otherwise), and script-hash or reserved headers throw `SigningAddressNotValidException`. A bech32 signer whose prefix disagrees with its payload (a `drep1` string wrapping a CC id or an address, a `stake1` string wrapping a base address) throws `SigningAddressNotValidException` instead of being signed with the key inside
- Output destinations are classified by the address header: only base key/key and enterprise addresses paying to a wallet key are sent as device-owned params; base key/script and pointer addresses paying to a wallet key are forwarded as third party (they were sent as base key/key or enterprise params, so the device signed a different address)
- Signing mode selection follows the ledgerjs rules: ordinary mode requires key-path certificate credentials, withdrawals and voters and no collateral inputs, collateral output, total collateral or reference inputs; multisig mode requires all of those as script hashes, third-party inputs and outputs and no pool retirement; anything else signs in plutus mode. Inputs no longer need a wallet path for ordinary mode
- Fixed DRep registration and committee cold resignation certificates dropping their anchor; the device signed the certificate without it, so the witness was rejected by the node after the user approved
- Pool registration and pool retirement certificates throw `NotSupportedError`; the previous mapping was incomplete (no relays, stake path sent as the pool key) and could never reach the device correctly
- [Breaking] `SignedTransactionDataX.witnessesVKey` takes named `cardanoPubAcc` and `tx` arguments and throws `InvalidTransactionError` when the body hash the device signed differs from the hash of the transaction body as it serializes now (computed fresh, since `blake2bHash256Hex()` can return the hash cached at parse time even after `copyWith`), instead of returning witnesses for a different body
- The transaction mapper throws `InvalidTransactionError` when a spent input or collateral is at a wallet base address whose payment key is beyond `maxDeriveAddressCount`; such inputs were silently treated as third party and the transaction would have been submitted without their witness
- Byron witness paths throw `UnsupportedError` instead of returning the Shelley payment key as the witness vkey
- Removed the leftover `freezed` and `json_serializable` build configuration and the unused `build_runner` dev dependency

## 0.6.2

- Updated `ledger_cardano_plus` to ^0.6.1

## 0.6.1

- Updated `ledger_cardano_plus` to ^0.5.10
- Added Ledger Cardano app v8 mappings for combined Conway delegation certificates
- Fixed Conway stake deregistration certificate mapping

## 0.6.0

- [Breaking] Updated cardano_flutter_sdk dependency to ^4.0.0
- Adapted mappers to new SDK API

## 0.5.9

- Updated Cardano SDK dependency to ^3.0.0

## 0.5.8

- Added option to enforce whether payload should be hashed for MessageSigning

## 0.5.7

- Support for Ledger Message Signing mapping

## 0.5.6

- Removed freezed dependency

## [0.5.5+1] - June 30, 2025

- Improved and expanded the README documentation for open-source/public use. No code changes.

## [0.5.5] - June 30, 2025

### Changes

- Updated deps

## [0.5.3] - 20th of November 2024

### Bug Fixes

- Updated deps to fix build with latest cardano sdk version

## [0.5.2] - 3rd of October

### Bug Fixes

- Updated types version and fixed runtime issues

## [0.5.1] - 26th of September

### Bug Fixes

- Fixed stake credential being used always to sign certs (instead of stake/dRep/ccHot/ccCold as applicable)

## [0.5.0] - 26th of September

### Changes

- Updated cardano sdk to fix some conway cbor parsing/encoding bugs

## [0.4.2] - 25th of September

### Changes

- Updated tx mapper to include voting procedures

## [0.4.1] - 4th of September

### Changes

- Fixed tx mapping issues for the new governance keys

## [0.4.0] - 4th of September

### Changes

- [Breaking] Updated sdk and types dependencies
- Fixed some issues when identifying creds to sign with for drep and CC keys

## [0.3.1] - 26th of August

### Changes

- Updated sdk and types dependencies

## [0.3.0] - 26th of August

### Changes

- Updated sdk and types dependencies

## [0.2.3] - 20th of August

### BugFix

- Fixed outputs parsing looking at more device-owned addresses
- Updated ledger_cardano_plus

## [0.2.2] - 17th of August

### BugFix

- Included missing datum hash mapping for alonzo outputs

## [0.2.1] - 12th of August

### BugFix

- Corrected inline datum mapping

## [0.2.0] - 12th of August

- Updated to also return the ledger pub account when mapping to ledger signature request
- Added mapping from ledger signature to witness

## [0.1.0] - 25th of July

- Initial release
