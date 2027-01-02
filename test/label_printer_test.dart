import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rehat_app/features/printer/application/label_printer_controller.dart';
import 'package:rehat_app/features/printer/data/label_printer_bridge.dart';
import 'package:rehat_app/shared/models/order_model.dart';

OrderModel _order({
  String id = 'o1',
  String queue = 'A-7',
  String name = 'Budi',
  String? table,
  OrderType type = OrderType.takeaway,
  String notes = '',
  List<OrderItemModel> items = const [],
}) =>
    OrderModel(
      id: id,
      queueNumber: queue,
      total: 0,
      status: OrderStatus.paid,
      createdAt: DateTime.utc(2026, 12, 12),
      customerName: name,
      tableNumber: table,
      orderType: type,
      notes: notes,
      items: items,
    );

const _kopiSusu = OrderItemModel(
  name: 'Kopi Susu',
  quantity: 2,
  price: 18000,
  size: 'regular',
  temperature: 'iced',
  sugarLevel: 50,
);
const _americano = OrderItemModel(name: 'Americano', quantity: 1, price: 15000);

/// Bridge palsu: mencatat stiker yang dicetak, bisa disetel gagal setelah N.
class _FakeLabelBridge implements LabelPrinterBridge {
  _FakeLabelBridge({this.isConnected = true});

  bool isConnected;
  int? failAfter;
  Completer<void>? gate;
  final printed = <CupLabel>[];

  @override
  bool get supported => true;

  @override
  Future<List<BtPrinter>> scan() async => const [];

  @override
  Future<bool> connect(BtPrinter printer) async => isConnected = true;

  @override
  Future<bool> connected() async => isConnected;

  @override
  Future<void> disconnect() async => isConnected = false;

  @override
  Future<bool> printLabel(CupLabel label) async {
    if (gate != null) await gate!.future;
    if (failAfter != null && printed.length >= failAfter!) return false;
    printed.add(label);
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('buildCupLabels', () {
    test('satu stiker per cup, urut item, bernomor n/total', () {
      final labels =
          buildCupLabels(_order(items: const [_kopiSusu, _americano]));

      expect(labels.map((l) => l.menu),
          ['Kopi Susu', 'Kopi Susu', 'Americano']);
      expect(labels.map((l) => '${l.index}/${l.total}'),
          ['1/3', '2/3', '3/3']);
      expect(labels.first.options, 'Reguler · Dingin · Gula 50%');
    });

    test('antrian, tipe, opsi & nama terisi dari pesanan', () {
      final label = buildCupLabels(_order(items: const [_kopiSusu])).first;
      expect(label.queue, 'A-7');
      expect(label.orderType, 'Bawa Pulang');
      expect(label.customer, 'Budi');
      expect(label.notes, isEmpty);
    });

    test('catatan pesanan ikut di SEMUA cup', () {
      final labels = buildCupLabels(_order(
          notes: ' es sedikit ', items: const [_kopiSusu, _americano]));
      expect(labels.map((l) => l.notes), everyElement('es sedikit'));
    });

    test('nomor meja ikut di nama; nama kosong → "Pelanggan"', () {
      final label = buildCupLabels(
              _order(name: '  ', table: '5', items: const [_americano]))
          .first;
      expect(label.customer, 'Pelanggan (Meja 5)');
    });

    test('pesanan tanpa item → tanpa stiker', () {
      expect(buildCupLabels(_order()), isEmpty);
    });

    test('menu yang dikecualikan server tidak mendapat stiker', () {
      OrderItemModel item(String name, bool? label) => OrderItemModel.fromJson(
          {'name': name, 'quantity': 1, 'print_label': label});
      final labels = buildCupLabels(_order(items: [
        item('Dimsum Goreng', false),
        item('Latte', true),
        item('Taro', null), // server lama: tetap dicetak
      ]));
      expect(labels.map((l) => l.menu), ['Latte', 'Taro']);
      expect(labels.last.total, 2);
    });

    test('dibatasi maksimum per pesanan (salah input qty tak habiskan rol)',
        () {
      final labels = buildCupLabels(_order(items: const [
        OrderItemModel(name: 'Es Teh', quantity: 100, price: 5000),
      ]));
      expect(labels, hasLength(maxCupLabelsPerOrder));
      expect(labels.last.total, maxCupLabelsPerOrder);
      expect(labels.last.index, maxCupLabelsPerOrder);
    });
  });

  group('LabelPrinterController', () {
    late _FakeLabelBridge bridge;
    late ProviderContainer container;

    void build({bool connected = true}) {
      bridge = _FakeLabelBridge(isConnected: connected);
      container = ProviderContainer(
        overrides: [labelPrinterBridgeProvider.overrideWithValue(bridge)],
      );
    }

    tearDown(() => container.dispose());

    LabelPrinterController ctrl() =>
        container.read(labelPrinterControllerProvider.notifier);

    test('printOrder mencetak semua stiker & melaporkan jumlahnya', () async {
      build();
      final n = await ctrl()
          .printOrder(_order(items: const [_kopiSusu, _americano]));
      expect(n, 3);
      expect(bridge.printed, hasLength(3));
      expect(container.read(labelPrinterControllerProvider).busy, isFalse);
    });

    test('berhenti di stiker pertama yang gagal (kertas habis)', () async {
      build();
      bridge.failAfter = 1;
      final n = await ctrl()
          .printOrder(_order(items: const [_kopiSusu, _americano]));
      expect(n, 1);
      expect(bridge.printed, hasLength(1));
    });

    test('auto-cetak hanya sekali per pesanan', () async {
      build();
      final order = _order(items: const [_kopiSusu]);
      await ctrl().autoPrintOnce(order);
      await ctrl().autoPrintOnce(order);
      expect(bridge.printed, hasLength(2)); // 2 cup, bukan 4
    });

    test('pemicu lunas ganda yang bersamaan tidak mencetak ganda', () async {
      build();
      bridge.gate = Completer<void>();
      final order = _order(items: const [_americano]);
      final a = ctrl().autoPrintOnce(order);
      final b = ctrl().autoPrintOnce(order);
      bridge.gate!.complete();
      await Future.wait([a, b]);
      expect(bridge.printed, hasLength(1));

      // Panggilan kedua tidak boleh mencabut tanda milik yang pertama.
      bridge.gate = null;
      await ctrl().autoPrintOnce(order);
      expect(bridge.printed, hasLength(1));
    });

    test('auto-cetak diam bila printer label tak tersambung', () async {
      build(connected: false);
      await ctrl().autoPrintOnce(_order(items: const [_americano]));
      expect(bridge.printed, isEmpty);
    });

    test('pesanan tanpa menu berstiker dianggap beres, printer mati sekalipun',
        () async {
      build(connected: false);
      final ok = await ctrl().autoPrintOnce(_order(items: const [
        OrderItemModel(
            name: 'Air Mineral', quantity: 1, price: 1, printsLabel: false),
      ]));
      expect(ok, isTrue);
      expect(bridge.printed, isEmpty);
    });

    test('auto-cetak yang gagal total boleh dicoba lagi', () async {
      build();
      bridge.failAfter = 0;
      final order = _order(items: const [_americano]);
      await ctrl().autoPrintOnce(order);
      expect(bridge.printed, isEmpty);

      bridge.failAfter = null; // kertas diganti
      await ctrl().autoPrintOnce(order);
      expect(bridge.printed, hasLength(1));
    });
  });
}
