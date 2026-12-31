import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../../core/storage/secure_storage.dart';
import '../../../core/utils/app_lifecycle.dart';
import '../../../shared/models/order_model.dart';
import '../data/label_printer_bridge.dart';
import 'printer_controller.dart';

/// Jembatan printer label sebagai provider agar bisa diganti saat pengujian.
final labelPrinterBridgeProvider =
    Provider<LabelPrinterBridge>((ref) => createLabelPrinterBridge());

/// Printer LABEL (Niimbot B3S): stiker 50×30mm, satu per cup.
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

  final Set<String> _autoPrinted = {};

  /// Auto-cetak stiker SEKALI per pesanan (dedupe), HANYA bila printer label
  /// sedang tersambung. Dipanggil begitu pesanan terdeteksi lunas.
  Future<void> autoPrintOnce(OrderModel order) async {
    // Tandai SEBELUM await apa pun: pencetakan stiker butuh beberapa detik per
    // stiker, dan pemicu lunas bisa datang dua kali (polling QRIS + aksi
    // kasir). Panggilan kedua langsung pulang di sini, jadi stiker tak
    // tercetak ganda. Bila tak satu stiker pun tercetak, tanda dicabut agar
    // pesanan ini bisa dicoba lagi.
    if (!_bridge.supported || !_autoPrinted.add(order.id)) return;
    var ok = false;
    try {
      if (await _bridge.connected()) ok = await printOrder(order) > 0;
    } finally {
      if (!ok) _autoPrinted.remove(order.id);
    }
  }

  /// Cetak stiker seluruh cup pesanan. Mengembalikan jumlah stiker yang
  /// berhasil (0 = gagal total / printer tak tersambung / pesanan kosong).
  Future<int> printOrder(OrderModel order) async {
    if (!_bridge.supported || state.busy) return 0;
    final labels = buildCupLabels(order);
    if (labels.isEmpty) return 0;
    state = state.copyWith(busy: true);
    var printed = 0;
    try {
      if (!await _ensureConnected()) {
        state = state.copyWith(busy: false, connected: false);
        return 0;
      }
      // Berurutan: SDK Niimbot menolak job baru selama job lain berjalan.
      for (final label in labels) {
        if (!await _bridge.printLabel(label)) break;
        printed++;
      }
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
        queue: 'RHT-1',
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
