import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rehat_app/features/admin/data/admin_report_repository.dart';
import 'package:rehat_app/features/finance/data/finance_repository.dart';
import 'package:rehat_app/features/finance/presentation/profit_loss_screen.dart';

void main() {
  test('SalesReport memisahkan pengeluaran operasional dan belanja bahan', () {
    final r = SalesReport.fromJson({
      'summary': {
        'net_profit': 530000,
        'expenses': 270000,
        'operating_expenses': 50000,
        'restock_expenses': 150000,
      },
    });
    expect(r.netProfit, 530000);
    expect(r.operatingExpenses, 50000);
    expect(r.restockExpenses, 150000);
    expect(r.expensesUnavailable, isFalse);
  });

  test('backend lama tanpa rincian menghasilkan null, bukan nol', () {
    final r = SalesReport.fromJson({'summary': {'expenses': 270000}});
    expect(r.operatingExpenses, isNull);
    expect(r.restockExpenses, isNull);
  });

  test('ProfitLoss membedakan belanja bahan null dari nol', () {
    expect(ProfitLoss.fromJson({}).restockRecorded, isNull);
    final p = ProfitLoss.fromJson(
        {'restock_recorded': 0, 'restock_vs_cogs_pct': 0});
    expect(p.restockRecorded, 0);
    expect(p.restockVsCogsPct, 0);
  });

  Future<void> pump(WidgetTester t, int pct) => t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: HppCheckCard(
              cogs: 12601500, restockRecorded: 126015 * pct, pct: pct),
        ),
      ));

  testWidgets('kartu Cek HPP memperingatkan bila belanja jauh di bawah HPP',
      (t) async {
    await pump(t, 30);
    expect(find.textContaining('jauh di bawah HPP'), findsOneWidget);
  });

  testWidgets('kartu Cek HPP tenang bila selisih wajar', (t) async {
    await pump(t, 95);
    expect(find.textContaining('sejalan dengan HPP'), findsOneWidget);
  });
}
