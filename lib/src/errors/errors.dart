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

/// The transaction body has CBOR map keys out of canonical order, so Ledger refuses it (status 0x6B3B,
/// "CBOR canonical order") or can't reproduce it. Reordering the keys would change the transaction id, so only
/// whoever built the transaction (usually a dApp) can fix it. A [NotSupportedError], so existing handlers still match.
class NonCanonicalKeyOrderError extends NotSupportedError {
  NonCanonicalKeyOrderError(super.message);
}

class InvalidTransactionError extends CardanoLedgerInteropError {
  InvalidTransactionError(super.message);
}
