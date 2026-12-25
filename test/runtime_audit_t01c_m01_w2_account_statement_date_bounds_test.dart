import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/features/accounts/account_statement_actions.dart';

void main() {
  testWidgets(
    'customer statement date picker rejects dates outside its supported interval',
    (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => pickAccountStatementDateRange(context),
              child: const Text('Choose statement period'),
            ),
          ),
        ),
      ));

      await tester.tap(find.text('Choose statement period'));
      await tester.pumpAndSettle();

      final picker = tester.widget<DateRangePickerDialog>(
        find.byType(DateRangePickerDialog),
      );
      final now = DateTime.now();
      expect(picker.firstDate, DateTime(2000));
      expect(picker.lastDate, DateTime(now.year + 10, 12, 31));
      expect(picker.initialDateRange?.start, DateTime(now.year, now.month, 1));
      expect(
        picker.initialDateRange?.end,
        DateTime(now.year, now.month, now.day),
      );
    },
  );
}
