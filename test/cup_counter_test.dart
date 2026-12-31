import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rehat_app/features/printer/application/cup_counter.dart';
import 'package:rehat_app/features/printer/application/label_printer_controller.dart';
import 'package:rehat_app/features/printer/data/label_printer_bridge.dart';
import 'package:rehat_app/shared/models/order_model.dart';

class _Label implements LabelPrinterBridge {
  final numbers = <String>[];
  @override
  bool get supported => true;
  @override
  Future<bool> connected() async => true;
  @override
  Future<bool> connect(BtPrinter p) async => true;
  @override
  Future<void> disconnect() async {}
  @override
  Future<List<BtPrinter>> scan() async => const [];
  @override
  Future<bool> printLabel(CupLabel label) async {
    numbers.add(label.number);
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Map<String, String> storage;
  // 31 Des 2026 21.00 WIB.
  final now = DateTime.utc(2026, 12, 31, 14);

  setUp(() {
    storage = {};
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
            (call) async {
      final args = call.arguments as Map;
      if (call.method == 'read') return storage[args['key']];
      if (call.method == 'write') storage[args['key']] = args['value'];
      return null;
    });
  });

  test('naik per cup, bukan per pesanan', () async {
    final c = CupCounter();
    expect(await c.reserve('a', 3, now: now), 1);
    expect(await c.reserve('b', 1, now: now), 4);
    expect(await c.reserve('c', 2, now: now), 5);
  });

  test('cetak ulang memakai nomor yang sama', () async {
    final c = CupCounter();
    await c.reserve('a', 2, now: now);
    await c.reserve('b', 1, now: now);
    expect(await c.reserve('a', 2, now: now), 1);
    expect(await c.reserve('c', 1, now: now), 4);
  });

  test('berlanjut setelah aplikasi dibuka lagi', () async {
    await CupCounter().reserve('a', 2, now: now);
    expect(await CupCounter().reserve('b', 1, now: now), 3);
    expect(await CupCounter().reserve('a', 2, now: now), 1);
  });

  test('kembali ke 1 saat ganti hari WIB', () async {
    final c = CupCounter();
    await c.reserve('a', 5, now: now);
    final besok = DateTime.utc(2026, 12, 31, 17, 1); // 00.01 WIB
    expect(await c.reserve('b', 1, now: besok), 1);
  });

  test('catatan rusak tidak membatalkan cetak', () async {
    storage['cup_counter_v1'] = '{rusak';
    expect(await CupCounter().reserve('a', 1, now: now), 1);
  });

  test('stiker: rehat-09, rehat-10; antrian pesanan tetap terpisah', () {
    final labels = buildCupLabels(
        OrderModel(
            id: 'a',
            queueNumber: 'RHT-3',
            total: 0,
            status: OrderStatus.paid,
            createdAt: now,
            items: const [OrderItemModel(name: 'Kopi', quantity: 2, price: 1)]),
        firstNumber: 9);
    expect(labels.map((l) => l.number), ['rehat-09', 'rehat-10']);
    expect(labels.map((l) => l.queue), ['RHT-3', 'RHT-3']);
  });

  test('lewat printer: pesanan berbeda berlanjut, juga setelah app ditutup',
      () async {
    final bridge = _Label();
    OrderModel order(String id, int cups) => OrderModel(
        id: id,
        queueNumber: 'RHT-1',
        total: 0,
        status: OrderStatus.preparing,
        createdAt: now,
        items: [OrderItemModel(name: 'Kopi', quantity: cups, price: 1)]);
    Future<void> session(List<OrderModel> orders) async {
      final c = ProviderContainer(
          overrides: [labelPrinterBridgeProvider.overrideWithValue(bridge)]);
      final ctrl = c.read(labelPrinterControllerProvider.notifier);
      await ctrl.printTest();
      for (final o in orders) {
        await ctrl.printOrder(o);
      }
      c.dispose();
    }

    await session([order('a', 2), order('b', 1)]);
    await session([order('c', 1), order('a', 2)]); // a = cetak ulang
    expect(bridge.numbers.where((n) => n != 'rehat-00'), [
      'rehat-01', 'rehat-02', 'rehat-03', //
      'rehat-04', 'rehat-01', 'rehat-02',
    ]);
  });

  test('ikut nomor server; tanpa server lanjut dari nomor terakhir', () async {
    final c = CupCounter();
    expect(await c.reserve('a', 2, now: now), 1);
    expect(await c.reserve('b', 2, serverFirst: 41, now: now), 41);
    expect(await c.reserve('a', 2, serverFirst: 30, now: now), 30);
    expect(await c.reserve('c', 1, now: now), 43);
    expect(
        OrderModel.fromJson(const {'id': 'x', 'first_item_number': 41})
            .firstItemNumber,
        41);
    expect(OrderModel.fromJson(const {'id': 'x'}).firstItemNumber, isNull);
  });
}
