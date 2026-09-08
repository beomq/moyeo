import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/repositories/auth_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test('successful logout runs pending-intent cleanup', () async {
    final client = SupabaseClient(
      'https://sign-out.invalid',
      'fixture-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    addTearDown(client.dispose);
    var cleanupCalls = 0;
    final repository = AuthRepository(
      client: client,
      onSignedOut: () async => cleanupCalls += 1,
    );

    final result = await repository.signOut();

    expect(_success(result), isTrue);
    expect(cleanupCalls, 1);
  });
}

bool _success(Result<bool, Exception> result) {
  late bool value;
  result.when(
    success: (data) => value = data,
    failure: (error) => fail('$error'),
  );
  return value;
}
