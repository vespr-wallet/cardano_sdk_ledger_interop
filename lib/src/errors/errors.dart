sealed class CardanoLedgerInteropError implements Exception {
  final String message;

  CardanoLedgerInteropError(this.message);

  @override
  String toString() {
    // ignore: no_runtimetype_tostring
    return "CardanoLedgerInteropError-$runtimeType:  $message";
  }
}

class NotSupportedError extends CardanoLedgerInteropError {
  NotSupportedError(super.message);
}

/// The transaction body has non-integer CBOR map keys (policy ids, asset names, withdrawals, voters) out of the
/// canonical order Ledger requires, so the device would refuse it (status 0x6B3B, "CBOR canonical order").
/// Reordering the keys would change the transaction id, so only whoever built the transaction (usually a dApp) can fix
/// it. A [NotSupportedError], so existing handlers still match.
class NonCanonicalKeyOrderError extends NotSupportedError {
  NonCanonicalKeyOrderError(super.message);
}

class InvalidTransactionError extends CardanoLedgerInteropError {
  InvalidTransactionError(super.message);
}
