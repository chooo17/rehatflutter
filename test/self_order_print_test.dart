import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:rehat_app/core/utils/app_lifecycle.dart';
import 'package:rehat_app/features/order/data/order_repository.dart';
import 'package:rehat_app/features/printer/application/label_printer_controller.dart';
import 'package:rehat_app/features/printer/application/printer_controller.dart';
import 'package:rehat_app/features/printer/application/self_order_print.dart';
import 'package:rehat_app/features/printer/data/label_printer_bridge.dart';
import 'package:rehat_app/features/printer/data/receipt_template.dart';
import 'package:rehat_app/shared/models/order_model.dart';

OrderModel _order(String id,
        {String source = 'app', String type = 'delivery', Duration ago = const Duration(minutes: 1)}) =>
    OrderModel.fromJson({
      'id': id,
      'queue_number': 'RHT-$id',
      'status': 'processing',
      'source': source,
      'order_type': type,
      'total': 18000,
      'customer_name': 'Sari',
      'ordered_at': DateTime.now().subtract(ago).toIso8601String(),
      'paid_at': DateTime.now().subtract(ago).toIso8601String(),
      'items': [
        {'name': 'Kopi Susu', 'quantity': 2, 'unit_price': 9000}
      ],
    });

class _Repo implements OrderRepository {
  List<OrderModel> orders = [];
  int listCalls = 0, detailCalls = 0;

  @override
  Future<List<OrderModel>> fetchAllOrders(
      {String? status, String? date, int page = 1, int limit = 30}) async {
    listCalls++;
    expect(status, 'processing');
    // Seperti server: daftar tidak mengirim `source` & `paid_at`.
    return [
      for (final o in orders)
        OrderModel(
            id: o.id,
            queueNumber: o.queueNumber,
            total: o.total,
            status: o.status,
            createdAt: o.createdAt)
    ];
  }

  @override
  Future<OrderModel> fetchDetailAdmin(String id) async {
    detailCalls++;
    return orders.firstWhere((o) => o.id == id);
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Receipt implements PrinterBridge {
  bool on = true, canConnect = true, ok = true;
  int connects = 0;
  final printed = <String>[];

  @override
  bool get supported => true;
  @override
  Future<bool> connected() async => on;
  @override
  Future<bool> connect(String address) async {
    connects++;
    return on = canConnect;
  }

  @override
  Future<void> disconnect() async => on = false;
  @override
  Future<bool> ensurePermissions() async => true;
  @override
  Future<List<BtPrinter>> paired() async => const [];
  @override
  Future<bool> printReceipt(String text, {List<int>? logoBytes}) async {
    printed.add(text);
    return ok;
  }
}

class _Label implements LabelPrinterBridge {
  bool on = true, canConnect = true;
  final printed = <CupLabel>[];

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
    await Future<void>.delayed(const Duration(milliseconds: 5));
    printed.add(label);
    return true;
  }
}

class _Log implements SelfOrderPrintLog {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String v) async => value = v;
}

final _job = Provider((ref) => SelfOrderPrint(ref));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() => initializeDateFormatting('id_ID'));

  late _Repo repo;
  late _Receipt receipt;
  late _Label label;
  late _Log log;
  late Map<String, String> storage;
  late ProviderContainer c;

  ProviderContainer open() => ProviderContainer(overrides: [
        orderRepositoryProvider.overrideWithValue(repo),
        printerBridgeProvider.overrideWithValue(receipt),
        labelPrinterBridgeProvider.overrideWithValue(label),
        selfOrderPrintLogProvider.overrideWithValue(log),
      ]);

  setUp(() {
    storage = {'printer_address': 'AA', 'label_printer_address': 'BB'};
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
            (call) async {
      final args = call.arguments as Map;
      if (call.method == 'read') return storage[args['key']];
      return null;
    });
    repo = _Repo();
    receipt = _Receipt();
    label = _Label();
    log = _Log()..value = '{"receipt":[],"label":[]}';
    c = open();
  });
  tearDown(() => c.dispose());

  Future<void> tick() => c.read(_job).tick();

  test('self order delivery: struk + stiker tercetak sekali', () async {
    repo.orders = [_order('1')];
    await tick();
    await tick();
    expect(receipt.printed, hasLength(1));
    expect(receipt.printed.single, contains('Cara Pesan  : Self Order'));
    expect(label.printed, hasLength(2));
    expect(label.printed.first.orderType, 'Self Order · Delivery');
    expect(repo.detailCalls, 1);
  });

  test('tidak tercetak ulang setelah aplikasi dibuka lagi', () async {
    repo.orders = [_order('1')];
    await tick();
    c.dispose();
    c = open();
    await tick();
    expect(receipt.printed, hasLength(1));
    expect(label.printed, hasLength(2));
  });

  test('pesanan kasir dilewati', () async {
    repo.orders = [_order('1', source: 'cashier', type: 'dine_in')];
    await tick();
    expect(receipt.printed, isEmpty);
    expect(label.printed, isEmpty);
  });

  test('pesanan yang dibayar lebih dari 2 jam lalu dilewati', () async {
    repo.orders = [_order('1', ago: const Duration(hours: 3))];
    await tick();
    expect(receipt.printed, isEmpty);
    expect(label.printed, isEmpty);
  });

  test('pertama kali jalan: pesanan yang sudah ada tidak dicetak', () async {
    log.value = null;
    repo.orders = [_order('1')];
    await tick();
    expect(receipt.printed, isEmpty);
    repo.orders = [_order('2'), _order('1')];
    await tick();
    expect(receipt.printed.single, contains('RHT-2'));
  });

  test('printer putus disambung ulang, lalu mencetak', () async {
    receipt.on = label.on = false;
    repo.orders = [_order('1')];
    await tick();
    expect(receipt.printed, hasLength(1));
    expect(label.printed, hasLength(2));
  });

  test('printer label mati: struk tetap keluar, stiker menyusul', () async {
    label.on = label.canConnect = false;
    repo.orders = [_order('1')];
    await tick();
    expect(receipt.printed, hasLength(1));
    expect(label.printed, isEmpty);
    label.on = true;
    await tick();
    expect(receipt.printed, hasLength(1));
    expect(label.printed, hasLength(2));
  });

  test('sambung ulang tidak dicoba tiap putaran', () async {
    receipt.on = receipt.canConnect = false;
    await tick();
    await tick();
    expect(receipt.connects, 1);
  });

  test('gagal cetak tidak langsung diulang (jeda semenit)', () async {
    receipt.ok = false;
    repo.orders = [_order('1')];
    await tick();
    await tick();
    expect(receipt.printed, hasLength(1));
  });

  test('HP tanpa printer / aplikasi di background tidak menembak server',
      () async {
    storage.clear();
    await tick();
    expect(repo.listCalls, 0);
    storage['printer_address'] = 'AA';
    c.read(appForegroundProvider.notifier).state = false;
    await tick();
    expect(repo.listCalls, 0);
  });

  test('stiker pesanan lain yang lunas berbarengan ikut tercetak', () async {
    final ctrl = c.read(labelPrinterControllerProvider.notifier);
    await Future.wait(
        [ctrl.autoPrintOnce(_order('1')), ctrl.autoPrintOnce(_order('2'))]);
    expect(label.printed.map((l) => l.queue),
        ['RHT-1', 'RHT-1', 'RHT-2', 'RHT-2']);
  });

  test('struk: keterangan muncul di template lama, tidak di pesanan kasir', () {
    expect(renderReceipt('A\nAntri {antrian}\n{items}', _order('1')).split('\n'),
        containsAllInOrder(['Antri RHT-1', 'Cara Pesan  : Self Order']));
    expect(renderReceipt('A\n{total}', _order('1')), startsWith('Cara Pesan'));
    expect(renderReceipt(defaultReceiptTemplate, _order('1', source: 'cashier')),
        isNot(contains('Self Order')));
  });
}
