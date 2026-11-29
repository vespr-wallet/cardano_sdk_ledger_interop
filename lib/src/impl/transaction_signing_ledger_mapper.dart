import "dart:typed_data";

import "package:cardano_dart_types/cardano_dart_types.dart";
import "package:ledger_cardano_plus/ledger_cardano_plus_models.dart";

import "../../cardano_sdk_ledger_interop.dart";
import "../extensions/certificate_x.dart";
import "../extensions/multi_asset_x.dart";
import "../extensions/required_signer_x.dart";
import "../extensions/tx_inputs_x.dart";
import "../extensions/tx_output_x.dart";
import "../extensions/voting_procedures_x.dart";
import "../extensions/withdrawal_x.dart";
import "../utils/derivation_utils.dart";
import "../utils/signing_mode_utils.dart";

class TransactionSigningLedgerMapper {
  const TransactionSigningLedgerMapper();

  Future<SignatureRequestData> toLedgerSigningRequest({
    required CardanoTransaction tx,
    required NetworkId networkId,
    required String xPubBech32,
    required int accountIndex,
    // Ideally this maxDeriveAddressCount should be based on the payment creds observed on chain
    required int maxDeriveAddressCount,
    required Map<UtxoAndIndex, Bech32OrBase58CardanoAddress> inputUtxoToAddress,
    // Ledger rebuilds the body from the parsed fields and signs that, so by default every body it would rebuild
    // differently is refused: proposal procedures, mixed set tags, body or integer map keys out of ascending order,
    // other map keys out of canonical order, indefinite lengths. Signers that sign the given bytes as they are
    // (Keystone) pass false to skip all of these. Checks that keep the witness paths correct still run.
    bool enforceLedgerKeyOrder = true,
  }) async {
    final body = tx.body;

    // ParsedTransaction has no proposals field; dropping them would make the device sign a different body
    if (enforceLedgerKeyOrder && (body.proposalProcedures?.isNotEmpty ?? false)) {
      throw NotSupportedError("Proposal procedures are not supported for Ledger signing");
    }

    // Ledger takes a single tagCborSets flag for all sets, so mixed encodings can't be reproduced
    final setTags = {
      for (final tags in [
        body.inputs.cborTags,
        body.collateral?.cborTags,
        body.referenceInputs?.cborTags,
        body.certs?.cborTags,
        body.requiredSigners?.cborTags,
      ])
        if (tags != null) tags.contains(258),
    };
    if (enforceLedgerKeyOrder && setTags.length > 1) {
      throw NotSupportedError("Mixed CBOR set tag (258) encoding is not supported for Ledger signing");
    }

    // Ledger rebuilds the body canonically from the parsed fields (definite lengths, ascending integer map keys),
    // so any other encoding would be signed as different bytes. cardano_dart_types keeps the original encoding.
    if (enforceLedgerKeyOrder) {
      if (!tx.hasAscendingBodyKeyOrder) {
        throw NotSupportedError("Transaction body keys are not in ascending order; Ledger can't reproduce this body");
      }
      _assertLedgerReproducible(body.serialize(forJson: false));
    }

    final credsData = await DerivationUtils.deriveCredsToSigningPath(
      xPubBech32: xPubBech32,
      accountIndex: accountIndex,
      maxDeriveAddressCount: maxDeriveAddressCount,
    );

    final derivedCredsToSigningPath = credsData.derivedCredsToSigningPath;
    final stakeCredentialsHex = credsData.stakeCredentialsHex;
    final cardanoPubAcc = credsData.cardanoPubAcc;
    final paymentCredsToSigningPath = credsData.paymentCredsToSigningPath;
    final changeCredsToSigningPath = credsData.changeCredsToSigningPath;

    final Map<UtxoAndIndex, LedgerSigningPath> inputUtxoToSigningPath = Map.fromEntries(
      inputUtxoToAddress.entries.map((entry) {
        final utxoAndIndex = entry.key;
        final addressBech32 = entry.value;
        final creds = CardanoAddress.fromBech32OrBase58(addressBech32).credentials;

        // No match means it's an external address
        final maybePath = derivedCredsToSigningPath[creds];
        if (maybePath == null) return null;

        return MapEntry(utxoAndIndex, maybePath);
      }).nonNulls,
    );

    // A spent UTxO at one of our base addresses whose payment key is past maxDeriveAddressCount would get no witness,
    // so fail here instead of after the user approved on the device. External inputs in the map stay third party.
    // ponytail: wallet enterprise addresses have no stake part to recognise them by; there the window is the caller's.
    for (final input in [...body.inputs.data, ...?body.collateral?.data]) {
      final utxo = "${input.transactionHash.hexValue}#${input.index}";
      final addressBech32 = inputUtxoToAddress[utxo];
      if (addressBech32 == null || inputUtxoToSigningPath.containsKey(utxo)) continue;
      final address = CardanoAddress.fromBech32OrBase58(addressBech32);
      // Script inputs that keep our stake key (DEX orders, contracts) need no payment-key witness: third party.
      final isOurKeyAddress =
          address.stakeCredentials == stakeCredentialsHex && address.credentialsType.value == CredentialType.key;
      if (isOurKeyAddress) {
        throw InvalidTransactionError(
          "Input $utxo is at a wallet address whose payment key is beyond the first $maxDeriveAddressCount addresses",
        );
      }
    }

    final parsedCertificates = body.certs?.certificates
        .map(
          (e) => e.toParsedCertificate(
            accountIndex: accountIndex,
            stakeCredsHex: stakeCredentialsHex,
            dRepKeyHashHex: cardanoPubAcc.dRepDerivation.value.credentialsHex,
            coldCredentialKeyHashHex: cardanoPubAcc.constitutionalCommitteeColdDerivation.value.hexCredential,
            hotCredentialKeyHashHex: cardanoPubAcc.constitutionalCommitteeHotDerivation.value.hexCredential,
          ),
        )
        .toList(growable: false);

    final parsedInputs = body.inputs.toParsedInputs(
      inputUtxoToSigningPath: inputUtxoToSigningPath,
    );
    final parsedOutputs = body.outputs.toParsedOutputs(
      paymentCredsToSigningPath: paymentCredsToSigningPath,
      changeCredsToSigningPath: changeCredsToSigningPath,
      stakingCredentialsHex: stakeCredentialsHex,
      accountIndex: accountIndex,
      enforceLedgerKeyOrder: enforceLedgerKeyOrder,
    );

    final parsedCollateralInputs = body.collateral?.toParsedInputs(inputUtxoToSigningPath: inputUtxoToSigningPath);
    final parsedWithdrawals = body.withdrawals?.toParsedWithdrawals(
      walletStakeCredsHex: stakeCredentialsHex,
      accountIndex: accountIndex,
    );
    final parsedVoterVotes = body.votingProcedures?.toParsedVoterVotes(
      accountIndex: accountIndex,
      dRepKeyHashHex: cardanoPubAcc.dRepDerivation.value.credentialsHex,
      hotCredentialKeyHashHex: cardanoPubAcc.constitutionalCommitteeHotDerivation.value.hexCredential,
      // TODOpoolKeyHashHex
      poolKeyHashHex: "TODO: UNSUPORTED YET",
    );

    final parsedRequiredSigners = body.requiredSigners?.toParsedRequiredSigners(
      derivedCredsToSigningPath: derivedCredsToSigningPath,
    );

    final parsedTransaction = ParsedTransaction(
      network: switch (body.networkId ?? networkId) {
        NetworkId.mainnet => CardanoNetwork.mainnet(),
        NetworkId.testnet => CardanoNetwork.preprod(),
      },
      inputs: parsedInputs,
      outputs: parsedOutputs,
      fee: body.fee.toBigInt(),
      ttl: body.ttl?.toBigInt(),
      certificates: parsedCertificates,
      withdrawals: parsedWithdrawals,
      // The body's key 7 is what gets signed, not whatever aux data happens to be attached
      auxiliaryData: body.metadataHash == null
          ? null
          : ParsedTxAuxiliaryData.arbitraryHash(hashHex: body.metadataHash!.hexEncode()),
      validityIntervalStart: body.validityStartInterval?.toBigInt(),
      mint: body.mint?.toParsedAssetGroups(),
      scriptDataHashHex: body.scriptDataHash?.toScriptDataHash(),
      collateralInputs: parsedCollateralInputs,
      requiredSigners: parsedRequiredSigners,
      includeNetworkId: body.networkId != null,
      collateralOutput: body.collateralReturn?.toParsedOutput(
        paymentCredsToSigningPath: paymentCredsToSigningPath,
        changeCredsToSigningPath: changeCredsToSigningPath,
        stakingCredentialsHex: stakeCredentialsHex,
        accountIndex: accountIndex,
        enforceLedgerKeyOrder: enforceLedgerKeyOrder,
      ),
      totalCollateral: body.totalCollateral?.toBigInt(),
      votingProcedures: parsedVoterVotes,
      donation: body.donation?.toBigInt(),
      treasury: body.currentTreasuryValue?.toBigInt(),
      referenceInputs: body.referenceInputs?.toParsedInputs(inputUtxoToSigningPath: inputUtxoToSigningPath),
    );
    final signingMode = determineSigningMode(parsedTransaction);

    /**
     * If true, serialize transactions with 258 tags for all sets (optional since Conway).
     * If false or not given, do not use the tags.
     */
    final options = ParsedTransactionOptions(
      // Inputs always contribute, so this is the one encoding in use unless the mixed-tag check was skipped
      tagCborSets: setTags.contains(true),
    );

    final ledgerSignRequest = ParsedSigningRequest(
      tx: parsedTransaction,
      signingMode: signingMode,
      additionalWitnessPaths: parsedRequiredSigners //
              ?.whereType<RequiredSignerPath>()
              .map((e) => e.path)
              .toList() ??
          [],
      options: options,
    );

    return SignatureRequestData(
      ledgerSignRequest: ledgerSignRequest,
      ledgerPubAccount: cardanoPubAcc,
    );
  }
}

extension ShelleyTransactionMapper on CardanoTransaction {
  @Deprecated("Use TransactionSigningLedgerMapper class instead to allow mocking for tests")
  Future<SignatureRequestData> toLedgerSigningRequest({
    required NetworkId networkId,
    required String xPubBech32,
    required int accountIndex,
    // Ideally this maxDeriveAddressCount should be based on the payment creds observed on chain
    required int maxDeriveAddressCount,
    required Map<UtxoAndIndex, Bech32OrBase58CardanoAddress> inputUtxoToAddress,
  }) =>
      const TransactionSigningLedgerMapper().toLedgerSigningRequest(
        tx: this,
        networkId: networkId,
        xPubBech32: xPubBech32,
        accountIndex: accountIndex,
        maxDeriveAddressCount: maxDeriveAddressCount,
        inputUtxoToAddress: inputUtxoToAddress,
      );
}

extension _Uint8ListX on Uint8List {
  ScriptDataHash toScriptDataHash() => ScriptDataHash(hexString: hexEncode());
}

/// Throws [NotSupportedError] on the first item in [value] that Ledger would re-encode differently:
/// indefinite-length lists, maps, byte strings and text strings, and maps whose integer keys are not ascending
/// (post-Alonzo outputs). Also [NonCanonicalKeyOrderError] on other maps whose keys Ledger refuses. Inline datums and
/// reference scripts are opaque byte strings here, matching what the device receives.
void _assertLedgerReproducible(CborValue value) {
  final (lengthType, kind) = switch (value) {
    CborList() => (value.type, "list"),
    CborMap() => (value.type, "map"),
    CborBytes() => (value.type, "byte string"),
    CborString() => (value.type, "text string"),
    _ => (CborLengthType.definite, ""),
  };
  if (lengthType == CborLengthType.indefinite) {
    throw NotSupportedError("Indefinite-length CBOR $kind in the transaction body; Ledger can't reproduce this body");
  }

  if (value is CborMap) {
    final keys = value.keys.toList();
    if (keys.every((key) => key is CborInt)) {
      final intKeys = keys.cast<CborInt>().map((key) => key.toBigInt()).toList();
      for (var i = 1; i < intKeys.length; i++) {
        if (intKeys[i] <= intKeys[i - 1]) {
          throw NotSupportedError("CBOR map keys are not in ascending order; Ledger can't reproduce this body");
        }
      }
    } else {
      _assertCanonicalKeyOrder(keys);
    }
    value.forEach((key, item) {
      _assertLedgerReproducible(key);
      _assertLedgerReproducible(item);
    });
  } else if (value is CborList) {
    value.forEach(_assertLedgerReproducible);
  }
}

/// The Ledger Cardano app's canonical map key order (`cbor_mapKeyFulfillsCanonicalOrdering` in LedgerHQ/app-cardano,
/// RFC 7049 section 3.9): shorter encoded keys first, equal lengths in ascending bytewise order, no duplicates.
/// The device checks it for policy ids and asset names (outputs and mint), withdrawals and voting procedures, and
/// refuses other orders with 0x6B3B mid-review. Integer-keyed maps are checked for ascending order separately.
void _assertCanonicalKeyOrder(Iterable<CborValue> keys) {
  List<int>? previous;
  for (final key in keys) {
    final encoded = cborEncode(key);
    if (previous != null && !_isCanonicallyBefore(previous, encoded)) {
      throw NonCanonicalKeyOrderError("CBOR map keys are not in canonical order; Ledger can't sign this body");
    }
    previous = encoded;
  }
}

bool _isCanonicallyBefore(List<int> previous, List<int> next) {
  if (previous.length != next.length) return previous.length < next.length;
  for (var i = 0; i < previous.length; i++) {
    if (previous[i] != next[i]) return previous[i] < next[i];
  }
  return false; // duplicate key
}
