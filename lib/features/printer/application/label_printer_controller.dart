import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../../core/storage/secure_storage.dart';
import '../../../core/utils/app_lifecycle.dart';
import '../../../shared/models/order_model.dart';
import '../data/label_printer_bridge.dart';
import 'cup_counter.dart';
import 'printer_controller.dart';

/// Jembatan printer label sebagai provider agar bisa diganti saat pengujian.
final labelPrinterBridgeProvider =
    Provider<LabelPrinterBridge>((ref) => createLabelPrinterBridge());

/// Printer LABEL (Niimbot B3S): stiker 55×40mm, satu per cup.
///
/// Berdiri sendiri, terpisah dari printer struk ([PrinterController]) — kasir
/// bisa memakai keduanya sekaligus, salah satunya, atau tidak sama sekali.
/// Status memakai [PrinterState] yang sama dgn printer struk.
class LabelPrinterController extends Notifier<PrinterState> {
  static const _kAddr = 'label_printer_address';
  static const _kName = 'label_printer_name';
  final FlutterSecureStorage _storage = appSecureStorage;
  late final LabelPrinterBridge _bridge;

  @override
  PrinterState build() {
    _bridge = ref.watch(labelPrinterBridgeProvider);
    if (_bridge.supported) {
      _loadSaved();
      // Sama dgn printer struk: koneksi bisa putus diam-diam di background.
      ref.listen<bool>(appForegroundProvider, (prev, next) {
        if (next && prev != true) refreshConnection();
      });
    }
    return PrinterState(supported: _bridge.supported);
  }

  Future<void> _loadSaved() async {
    String? addr, name;
    try {
      addr = await _storage.read(key: _kAddr);
      name = await _storage.read(key: _kName);
    } catch (_) {
      return;
    }
    if (addr != null) {
      final conn = await _bridge.connected();
      state = state.copyWith(address: addr, deviceName: name, connected: conn);
    }
  }

  /// Pindai printer Niimbot di sekitar.
  Future<List<BtPrinter>> scan() => _bridge.scan();

  /// Sambungkan & simpan sebagai printer label default.
  Future<bool> connectTo(BtPrinter p) async {
    state = state.copyWith(busy: true);
    final ok = await _bridge.connect(p);
    if (ok) {
      try {
        await _storage.write(key: _kAddr, value: p.address);
        await _storage.write(key: _kName, value: p.name);
      } catch (_) {}
    }
    state = state.copyWith(
      busy: false,
      connected: ok,
      address: ok ? p.address : null,
      deviceName: ok ? p.name : null,
    );
    return ok;
  }

  Future<void> disconnect() async {
    await _bridge.disconnect();
    state = state.copyWith(connected: false);
  }

  Future<void> refreshConnection() async {
    if (!_bridge.supported) return;
    state = state.copyWith(connected: await _bridge.connected());
  }

  Future<bool> _ensureConnected() async {
    if (await _bridge.connected()) return true;
    String? addr = state.address;
    String? name = state.deviceName;
    if (addr == null) {
      try {
        addr = await _storage.read(key: _kAddr);
        name = await _storage.read(key: _kName);
      } catch (_) {}
    }
    if (addr == null) return false;
    return _bridge.connect(BtPrinter(name ?? '', addr));
  }

  /// Ada printer yang pernah dipilih di perangkat ini.
  Future<bool> hasSavedPrinter() async =>
      _bridge.supported &&
      (state.address ?? await _storage.read(key: _kAddr)) != null;

  /// Sambungkan ulang ke printer tersimpan bila koneksinya putus (mis. aplikasi
  /// baru dibuka). Diam bila sedang dipakai / belum pernah memilih printer.
  Future<bool> reconnectSaved() async {
    if (!_bridge.supported || state.busy) return false;
    state = state.copyWith(busy: true);
    var ok = false;
    try {
      ok = await _ensureConnected();
    } catch (_) {
    } finally {
      state = state.copyWith(busy: false, connected: ok);
    }
    return ok;
  }

  final Set<String> _autoPrinted = {};
  final Map<String, Future<bool>> _autoPrinting = {};

  /// Auto-cetak stiker SEKALI per pesanan (dedupe). Printer tersimpan yang
  /// putus disambungkan dulu. Dipanggil begitu pesanan terdeteksi lunas.
  /// `true` = stiker pesanan ini sudah tercetak (sekarang atau sebelumnya).
  Future<bool> autoPrintOnce(OrderModel order) {
    if (!_bridge.supported) return Future.value(false);
    if (_autoPrinted.contains(order.id)) return Future.value(true);
    // Hanya berisi menu tanpa stiker (snack, air mineral, …): sudah beres.
    if (buildCupLabels(order).isEmpty) return Future.value(true);
    // Pemicu lunas bisa datang dua kali (polling + aksi kasir) selagi masih
    // mencetak: yang kedua ikut menunggu hasil yang pertama.
    return _autoPrinting[order.id] ??= _autoPrint(order);
  }

  Future<bool> _autoPrint(OrderModel order) async {
    try {
      // Printer mungkin sedang mencetak pesanan lain (kasir & self order bisa
      // lunas berbarengan) atau menyambung — tunggu giliran, jangan dilewati.
      do {
        while (state.busy) {
          await Future<void>.delayed(const Duration(milliseconds: 200));
        }
        if (!await _bridge.connected() && !await reconnectSaved()) {
          if (state.busy) continue; // printer keburu dipakai yang lain
          state = state.copyWith(connected: false);
          return false;
        }
      } while (state.busy);
      return await printOrder(order) > 0;
    } finally {
      _autoPrinting.remove(order.id);
    }
  }

  /// Cetak stiker seluruh cup pesanan. Mengembalikan jumlah stiker yang
  /// berhasil (0 = gagal total / printer tak tersambung / pesanan kosong).
  Future<int> printOrder(OrderModel order) async {
    if (!_bridge.supported || state.busy) return 0;
    final cups = buildCupLabels(order).length;
    if (cups == 0) return 0;
    state = state.copyWith(busy: true);
    var printed = 0;
    try {
      if (!await _ensureConnected()) {
        state = state.copyWith(busy: false, connected: false);
        return 0;
      }
      final first = await ref
          .read(cupCounterProvider)
          .reserve(order.id, cups, serverFirst: order.firstItemNumber);
      final labels = buildCupLabels(order, firstNumber: first);
      // Berurutan: SDK Niimbot menolak job baru selama job lain berjalan.
      for (final label in labels) {
        if (!await _bridge.printLabel(label)) break;
        printed++;
      }
      if (printed > 0) _autoPrinted.add(order.id);
      state = state.copyWith(busy: false, connected: true);
      return printed;
    } catch (_) {
      state = state.copyWith(busy: false);
      return printed;
    }
  }

  /// Tes cetak satu stiker contoh (dari layar pengaturan).
  Future<bool> printTest() async {
    if (!_bridge.supported || state.busy) return false;
    state = state.copyWith(busy: true);
    try {
      if (!await _ensureConnected()) {
        state = state.copyWith(busy: false, connected: false);
        return false;
      }
      final ok = await _bridge.printLabel(const CupLabel(
        number: 'rehat-00',
        queue: 'RHT-0',
        orderType: 'Dine-in',
        menu: 'Tes Printer Label',
        options: 'Reguler · Dingin · Gula 50%',
        customer: 'Rehat',
        index: 1,
        total: 1,
        notes: 'es sedikit',
      ));
      state = state.copyWith(busy: false, connected: true);
      return ok;
    } catch (_) {
      state = state.copyWith(busy: false);
      return false;
    }
  }
}

final labelPrinterControllerProvider =
    NotifierProvider<LabelPrinterController, PrinterState>(
        LabelPrinterController.new);
