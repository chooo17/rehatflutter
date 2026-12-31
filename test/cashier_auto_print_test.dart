import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:rehat_app/features/auth/application/auth_controller.dart';
import 'package:rehat_app/features/menu/application/cart_controller.dart';
import 'package:rehat_app/features/menu/presentation/cart_screen.dart';
import 'package:rehat_app/features/order/data/order_repository.dart';
import 'package:rehat_app/features/printer/application/label_printer_controller.dart';
import 'package:rehat_app/features/printer/application/printer_controller.dart';
import 'package:rehat_app/features/printer/data/label_printer_bridge.dart';
import 'package:rehat_app/features/printer/data/printer_bridge.dart' as receipt;
import 'package:rehat_app/shared/models/cart_item_model.dart';
import 'package:rehat_app/shared/models/menu_item_model.dart';
import 'package:rehat_app/shared/models/order_model.dart';

class _Repo implements OrderRepository {
  @override
  Future<CheckoutResult> createCashierOrder({
    required List<CartItemModel> items,
    OrderType orderType = OrderType.dineIn,
    String? notes,
    String? customerName,
    bool payNow = true,
    PaymentMethod paymentMethod = PaymentMethod.cash,
  }) async =>
      const CheckoutResult(
          orderId: 'o1',
          queueNumber: 'RHT-1',
          subtotal: 18000,
          discountAmount: 0,
          total: 18000,
          paymentMethod: PaymentMethod.cash,
          paymentStatus: 'paid');

  // Jaringan sungguhan butuh waktu; selama itu keranjang sudah kosong dan
  // panel kasir hilang dari layar HP.
  @override
  Future<OrderModel> fetchDetailAdmin(String id) async {
    await Future<void>.delayed(const Duration(milliseconds: 300));
    return OrderModel(
        id: id,
        queueNumber: 'RHT-1',
        total: 18000,
        status: OrderStatus.preparing,
        createdAt: DateTime.now(),
        items: const [
          OrderItemModel(name: 'Kopi Susu', quantity: 1, price: 18000)
        ]);
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Receipt implements receipt.PrinterBridge {
  _Receipt(this.on, this.canConnect);
  bool on;
  final bool canConnect;
  int printed = 0;
  @override
  bool get supported => true;
  @override
  Future<bool> connected() async => on;
  @override
  Future<bool> connect(String address) async => on = canConnect;
  @override
  Future<void> disconnect() async => on = false;
  @override
  Future<bool> ensurePermissions() async => true;
  @override
  Future<List<BtPrinter>> paired() async => const [];
  @override
  Future<bool> printReceipt(String text, {List<int>? logoBytes}) async {
    printed++;
    return true;
  }
}

class _Label implements LabelPrinterBridge {
  _Label(this.on, this.canConnect);
  bool on;
  final bool canConnect;
  int printed = 0;
  @override
  bool get supported => true;
  @override
  Future<List<BtPrinter>> scan() async => const [];
  @override
  Future<bool> connect(BtPrinter p) async => on = canConnect;
  @override
  Future<bool> connected() async => on;
  @override
  Future<void> disconnect() async => on = false;
  @override
  Future<bool> printLabel(CupLabel label) async {
    printed++;
    return true;
  }
}

void main() {
  setUpAll(() => initializeDateFormatting('id_ID'));

  Future<(_Receipt, _Label)> payCash(WidgetTester tester,
      {bool on = true, bool canConnect = true}) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
        (call) async {
      if (call.method != 'read') return null;
      return const {
        'printer_address': 'AA',
        'label_printer_address': 'BB'
      }[(call.arguments as Map)['key']];
    });
    final r = _Receipt(on, canConnect), l = _Label(on, canConnect);
    final c = ProviderContainer(overrides: [
      isAdminProvider.overrideWithValue(true),
      orderRepositoryProvider.overrideWithValue(_Repo()),
      printerBridgeProvider.overrideWithValue(r),
      labelPrinterBridgeProvider.overrideWithValue(l),
    ]);
    addTearDown(c.dispose);
    c.read(cartControllerProvider.notifier).add(MenuItemModel.fromJson(const {
          'id': 'm1',
          'name': 'Kopi Susu',
          'price': 18000,
          'is_available': true
        }));
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, __) => const CartScreen()),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: c, child: MaterialApp.router(routerConfig: router)));
    await tester.pump();
    await tester.enterText(find.byType(TextField).first, 'Budi');
    await tester.tap(find.textContaining('Tunai').last);
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      // Gambar stiker dirender mesin grafis, di luar waktu semu tes.
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)));
    }
    return (r, l);
  }

  testWidgets('bayar tunai di HP: struk & stiker tercetak otomatis',
      (tester) async {
    final (r, l) = await payCash(tester);
    expect(r.printed, 1);
    expect(l.printed, 1);
    expect(find.byType(AlertDialog), findsOneWidget);
  });

  testWidgets('printer putus: disambungkan dulu lalu mencetak',
      (tester) async {
    final (r, l) = await payCash(tester, on: false);
    expect(r.printed, 1);
    expect(l.printed, 1);
  });

  testWidgets('printer mati: pesanan tetap jadi & kasir diberi tahu',
      (tester) async {
    final (r, l) = await payCash(tester, on: false, canConnect: false);
    expect(r.printed + l.printed, 0);
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.textContaining('Nota & Label belum tercetak'), findsOneWidget);
  });
}
