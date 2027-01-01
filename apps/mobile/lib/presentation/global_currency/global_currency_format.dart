import 'package:moyeo/core/util/currency_util.dart';
import 'package:moyeo/data/models/global_currency_models.dart';

String formatMinorAmount(BigInt amount, String currency, int exponent) =>
    CurrencyUtil.formatMinorWithCode(amount, currency, exponent);

String fxProvenanceLabel(FxSnapshot fx) => switch (fx.kind) {
  FxKind.sameCurrency => '동일 통화 · 확정',
  FxKind.manualActual => '직접 입력 · 실제 결제액 · 확인 필요',
  FxKind.reference => _referenceLabel(fx),
  FxKind.legacyUnknown => '이전 기록 · 환율 출처 확인 필요',
};

String _referenceLabel(FxSnapshot fx) {
  final rateDate = fx.rateDate ?? '날짜 없음';
  // 적은 지 오래된 것이 아니라, 적을 때 이미 오래된 환율이었는지를 본다.
  final stale =
      fx.quotedAt == null ||
      (fx.fetchedAt ?? DateTime.now()).difference(fx.quotedAt!).inHours > 48;
  return '${fx.provider ?? '기준 환율'} · $rateDate${stale ? ' · 오래된 환율 검토' : ' · 기준 환율'}';
}
