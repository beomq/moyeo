part of 'fixture.dart';

const _mealId = '00000000-0000-4000-8000-000000000005';
const _version = {'revision': '12', 'viewer_revision': '0'};
const _ledger = {
  'expense_id': _mealId,
  'original_amount_minor': '30000',
  'original_currency': 'KRW',
  'base_amount_minor': '30000',
  'base_currency': 'KRW',
  'fx_to_base': '1',
  'fx_kind': 'same_currency',
  'provider': null,
  'quoted_at': null,
  'rate_date': null,
  'fetched_at': null,
  'confirmed_by': null,
  'confirmed_at': _stamp,
};

Map<String, Object?> _participant(String id) => {
  'user_id': id,
  'is_settled': false,
  'settled_at': null,
};

Map<String, Object?> get _meal => {
  ...ProfileFixture._record,
  'id': _mealId,
  'title': '공동 식사',
  'currency': 'KRW',
  'total_amount': 30000,
  'amount_base': 30000,
  'fx_rate': 1,
  'paid_by': profileViewer,
  'visibility': 'trip',
  'usage_type': 'shared',
  'split_type': 'equal',
  'settlement_status': 'unsplit',
  'expense_date': _date,
  'expense_participants': [
    for (final (i, id) in _members.keys.indexed)
      {
        ..._participant(id),
        'id': '00000000-0000-4000-8000-00000000001$i',
        'expense_id': _mealId,
        'amount': 10000,
      },
  ],
};

// Gross balances include the payer's own share; pending counts only debts.
List<Map<String, String>> _balances({required bool pending}) => [
  for (final id in _members.keys)
    {
      'user_id': id,
      'paid_minor': id != profileViewer ? '0' : pending ? '20000' : '30000',
      'owed_minor': pending && id == profileViewer ? '0' : '10000',
      'net_minor': id == profileViewer ? '20000' : '-10000',
    },
];

Object _snapshot(Map<String, dynamic> params) {
  if (params.length != 1 || params['p_trip_id'] != profileTrip) {
    throw StateError('Expected profile trip snapshot');
  }
  return {
    ..._version,
    'base_currency': 'KRW',
    'exponent': 0,
    'public_count': 1,
    'visible_count': 1,
    'ledger_count': 1,
    'confirmed_total_minor': '30000',
    'shared_total_minor': '30000',
    'complete': true,
    'reasons': [],
    'balances': _balances(pending: false),
    'active_batch': null,
    'batch_history': [],
    'pending': {
      'expense_ids': [_mealId],
      'expense_count': 1,
      'share_count': 2,
      'outstanding_minor': '20000',
      'balances': _balances(pending: true),
    },
  };
}

Object _page(Map<String, dynamic> params) {
  if (params.length != 6 ||
      params['p_trip_id'] != profileTrip ||
      params['p_revision'] != _version['revision'] ||
      params['p_viewer_revision'] != _version['viewer_revision'] ||
      !params.containsKey('p_after_date') ||
      params['p_after_date'] != null ||
      !params.containsKey('p_after_id') ||
      params['p_after_id'] != null ||
      params['p_limit'] != 100) {
    throw StateError('Expected initial profile expense page');
  }
  return {
    ..._version,
    'next': null,
    'rows': [
      {
        ..._meal,
        'ledger': _ledger,
        'shares': [
          for (final id in _members.keys)
            {..._participant(id), 'amount_minor': '10000'},
        ],
        'settlement_kind': 'open',
        'can_confirm_direct_receipt': true,
        'reasons': [],
        'legacy_closed': false,
        'batch_id': null,
        'batch': null,
        'batch_history': [],
        'waiting': false,
      },
    ],
  };
}
