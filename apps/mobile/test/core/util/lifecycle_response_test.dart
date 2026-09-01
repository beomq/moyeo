import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/lifecycle_response.dart';

void main() {
  group('isCompletedLifecycleResponse', () {
    test('accepts only the completed terminal response', () {
      expect(isCompletedLifecycleResponse({'status': 'completed'}), isTrue);
    });

    test('rejects nonterminal and detail-bearing responses', () {
      expect(isCompletedLifecycleResponse({'status': 'failed'}), isFalse);
      expect(
        isCompletedLifecycleResponse({
          'status': 'completed',
          'jobId': 'hidden',
        }),
        isFalse,
      );
      expect(isCompletedLifecycleResponse(null), isFalse);
    });
  });
}
