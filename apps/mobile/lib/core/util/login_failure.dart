import 'package:supabase_flutter/supabase_flutter.dart';

bool needsLogin(Exception? failure) => switch (failure) {
  AuthSessionMissingException() || AuthInvalidJwtException() => true,
  AuthException(statusCode: '401') => true,
  AuthException(:final code) => const {
    'bad_jwt',
    'invalid_jwt',
    'session_expired',
    'session_not_found',
    'refresh_token_not_found',
    'refresh_token_already_used',
  }.contains(code),
  PostgrestException(:final code) => const {
    '401',
    'PGRST301',
    'PGRST302',
    'PGRST303',
  }.contains(code),
  _ => false,
};
