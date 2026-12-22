const me = '00000000-0000-4000-8000-000000000000';
String uuid(int n) => '00000000-0000-4000-8000-${n.toString().padLeft(12, '0')}';

Map<String, Object?> row(int n) => {
  'id': uuid(n), 'title': '동명 여행', 'city': '도쿄',
  'base_currency': 'KRW', 'exponent': 0,
  'spending': [{'title': '식사', 'amount_minor': '125', 'legacy_amount': null}],
  'companions': [
    for (final person in [101, 102])
      {'id': uuid(person), 'name': '동행', 'avatar_url': null},
  ],
};
