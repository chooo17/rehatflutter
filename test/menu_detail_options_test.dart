import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:rehat_app/features/auth/application/auth_controller.dart';
import 'package:rehat_app/features/menu/application/cart_controller.dart';
import 'package:rehat_app/features/menu/data/menu_repository.dart';
import 'package:rehat_app/features/menu/presentation/menu_detail_screen.dart';
import 'package:rehat_app/features/review/data/review_repository.dart';
import 'package:rehat_app/shared/models/cart_item_model.dart';
import 'package:rehat_app/shared/models/menu_item_model.dart';

final _item = MenuItemModel.fromJson(const {
  'id': 'm1',
  'name': 'Kopi Susu',
  'price': 18000,
  'is_available': true,
  'options': {
    'sizes': ['regular'],
    'temperatures': ['iced', 'hot'],
    'sugar_levels': [0, 50, 100],
  },
});

void main() {
  /// Buka detail menu, ketuk [taps], tambah ke keranjang → baris keranjang.
  Future<CartItemModel> add(WidgetTester tester,
      {required bool admin, List<String> taps = const []}) async {
    tester.view.physicalSize = const Size(400, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = ProviderContainer(overrides: [
      isAdminProvider.overrideWithValue(admin),
      isGuestProvider.overrideWithValue(true),
      menuDetailProvider('m1').overrideWith((ref) => _item),
      itemReviewsProvider('m1').overrideWith((ref) => const []),
    ]);
    addTearDown(c.dispose);
    final router = GoRouter(initialLocation: '/d', routes: [
      GoRoute(path: '/', builder: (_, __) => const Scaffold(), routes: [
        GoRoute(path: 'd', builder: (_, __) => const MenuDetailScreen(id: 'm1')),
      ]),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: c, child: MaterialApp.router(routerConfig: router)));
    await tester.pumpAndSettle();
    for (final t in taps) {
      await tester.tap(find.text(t));
      await tester.pump();
    }
    await tester.tap(find.text('Tambah ke Keranjang'));
    await tester.pumpAndSettle();
    return c.read(cartControllerProvider).single;
  }

  testWidgets('kasir langsung tambah: tanpa keterangan opsi', (tester) async {
    final line = await add(tester, admin: true);
    expect(line.customizationSummary, isEmpty);
    expect(line.customizationJson, isEmpty);
  });

  testWidgets('kasir: hanya opsi yang diketuk yang ikut', (tester) async {
    final line = await add(tester, admin: true, taps: ['50%']);
    expect(line.customizationSummary, 'Gula 50%');
  });

  testWidgets('kasir: ketuk lagi membatalkan pilihan', (tester) async {
    final line = await add(tester, admin: true, taps: ['Panas', '50%', 'Panas']);
    expect(line.customizationSummary, 'Gula 50%');
  });

  testWidgets('pelanggan: pilihan awal tetap seperti semula', (tester) async {
    final line = await add(tester, admin: false);
    expect(line.customizationSummary, 'Dingin · Gula 100%');
  });
}
