import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rehat_app/features/printer/application/cup_counter.dart';
import 'package:rehat_app/features/printer/data/cup_label.dart';
import 'package:rehat_app/shared/models/order_model.dart';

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
}
