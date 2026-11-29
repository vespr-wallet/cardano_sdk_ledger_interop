import "package:cardano_dart_types/cardano_dart_types.dart";
import "package:ledger_cardano_plus/ledger_cardano_plus_models.dart";

extension OutputDatumHashX on OutputDatum_Hash {
  ParsedDatumHash toParsedDatumHash() => ParsedDatumHash(
        datumHashHex: datumHash.hexEncode(),
      );
}

extension OutputDatumX on OutputDatum {
  /// Ledger only gets inline datums that are plain definite bytes (the tag 24 wrapped encoding); anything else throws
  /// [UnimplementedError]. With [enforceLedgerKeyOrder] off (Keystone signs the given bytes as they are), the datum
  /// is passed on opaque, as its raw CBOR encoding: no witness path depends on it.
  ParsedDatum toParsedDatum({required bool enforceLedgerKeyOrder}) => switch (this) {
        OutputDatum_Hash(datumHash: final datumHash) => ParsedDatum.hash(
            datumHashHex: datumHash.hexEncode(),
          ),
        OutputDatum_Inline(plutusData: PlutusData_DefiniteBytes(:final bytes)) => ParsedDatum.inline(
            datumHex: bytes.hexEncode(),
          ),
        OutputDatum_Inline(:final plutusData) when !enforceLedgerKeyOrder => ParsedDatum.inline(
            datumHex: cborEncode(plutusData.serialize(forJson: false)).hexEncode(),
          ),
        OutputDatum_Inline() => throw UnimplementedError(),
      };
}
