import 'package:flutter/material.dart';

const genericExpenseNotFoundCopy = '경비를 찾을 수 없습니다.';

class ExpenseNotFoundState extends StatelessWidget {
  const ExpenseNotFoundState({super.key});

  @override
  Widget build(BuildContext context) {
    return const Center(child: Text(genericExpenseNotFoundCopy));
  }
}
