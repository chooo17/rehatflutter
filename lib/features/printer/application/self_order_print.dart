import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/secure_storage.dart';
import '../../../core/utils/app_lifecycle.dart';
import '../../../shared/models/order_model.dart';
import '../../auth/application/auth_controller.dart';
import '../../order/data/order_repository.dart';
import 'label_printer_controller.dart';
import 'printer_controller.dart';

/// Pesanan lunas yang lebih lama dari ini tidak dicetak otomatis lagi (mis.
/// aplikasi kasir baru dibuka siang hari) — supaya printer tak memuntahkan
/// tumpukan struk basi.
const Duration selfOrderPrintWindow = Duration(hours: 2);

/// Batas percobaan cetak per pesanan per printer, berjarak semenit. Printer
/// kadang melapor gagal padahal kertas sudah keluar; tanpa batas, pesanan yang
/// sama akan tercetak terus. Setelah itu kasir mencetak manual.
const int selfOrderMaxAttempts = 3;

/// Catatan pesanan yang sudah ditangani, supaya tak tercetak ulang setelah
/// aplikasi dibuka lagi. `null` = belum pernah ada catatan.
abstract class SelfOrderPrintLog {
  Future<String?> read();
  Future<void> write(String value);
}

class _SecurePrintLog implements SelfOrderPrintLog {
  static const _key = 'self_order_print_log_v1';

  @override
  Future<String?> read() => appSecureStorage.read(key: _key);

  @override
  Future<void> write(String value) =>
      appSecureStorage.write(key: _key, value: value);
}

final selfOrderPrintLogProvider =
    Provider<SelfOrderPrintLog>((ref) => _SecurePrintLog());

/// Cetak otomatis pesanan yang dibayar pelanggan dari HP sendiri (self order,
/// termasuk delivery). Pembayarannya masuk lewat webhook ke server, jadi HP
/// kasir harus mengeceknya sendiri secara berkala.
///
/// Hanya jalan di HP kasir yang pernah memilih printer, selama aplikasi terbuka.
class SelfOrderPrint {
  SelfOrderPrint(this._ref);

  final Ref _ref;

  /// Id pesanan yang sudah beres per printer (urut lama → baru).
  List<String>? _receiptDone;
  List<String>? _labelDone;
  bool _firstRun = false;
  bool _running = false;
  DateTime? _lastReconnect;
  final _attempts = <String, ({int count, DateTime last})>{};

  /// Satu putaran pengecekan. Aman dipanggil kapan saja; putaran yang masih
  /// berjalan tidak ditumpuk.
  Future<void> tick() async {
    if (_running || !_ref.read(appForegroundProvider)) return;
    _running = true;
    try {
      await _run();
    } catch (_) {
      // Jaringan/penyimpanan bermasalah → coba lagi di putaran berikutnya.
    } finally {
      _running = false;
    }
  }

  Future<void> _run() async {
    final receipt = _ref.read(printerControllerProvider.notifier);
    final label = _ref.read(labelPrinterControllerProvider.notifier);
    final repo = _ref.read(orderRepositoryProvider);
    final hasReceipt = await receipt.hasSavedPrinter();
    final hasLabel = await label.hasSavedPrinter();
    if (!hasReceipt && !hasLabel) return;

    await _loadLog();
    await _reconnect(hasReceipt ? receipt : null, hasLabel ? label : null);

    // Pesanan lunas langsung berstatus 'processing' di server.
    final orders = await repo.fetchAllOrders(status: 'processing', limit: 50);
    // Pertama kali fitur ini jalan: pesanan yang sudah ada dianggap beres.
    if (_firstRun) {
      _firstRun = false;
      for (final o in orders) {
        _markDone(_receiptDone!, o.id);
        _markDone(_labelDone!, o.id);
      }
      await _saveLog();
      return;
    }

    for (final o in orders.reversed) {
      final needReceipt = !_receiptDone!.contains(o.id);
      final needLabel = !_labelDone!.contains(o.id);
      if (!needReceipt && !needLabel) continue;

      // `source` & `paid_at` hanya ada di detail.
      final OrderModel order;
      try {
        order = await repo.fetchDetailAdmin(o.id);
      } catch (_) {
        continue;
      }
      final paidAt = order.paidAt ?? order.createdAt;
      final skip = !order.isSelfOrder ||
          DateTime.now().difference(paidAt) > selfOrderPrintWindow;

      // Printer yang tak dipakai di HP ini dianggap beres, supaya tak ada
      // tumpukan cetakan saat printernya baru dipasang nanti.
      if (needReceipt &&
          (skip ||
              !hasReceipt ||
              await _print(
                  'r${o.id}',
                  () => _ref.read(printerControllerProvider).connected,
                  () => receipt.autoPrintOnce(order)))) {
        _markDone(_receiptDone!, o.id);
        await _saveLog();
      }
      if (needLabel &&
          (skip ||
              !hasLabel ||
              await _print(
                  'l${o.id}',
                  () => _ref.read(labelPrinterControllerProvider).connected,
                  () => label.autoPrintOnce(order)))) {
        _markDone(_labelDone!, o.id);
        await _saveLog();
      }
    }
  }

  /// `true` bila pesanan ini tak perlu dicoba lagi di printer tsb. Printer yang
  /// belum tersambung tidak dihitung sebagai percobaan.
  Future<bool> _print(
      String key, bool Function() connected, Future<bool> Function() print) async {
    if (!connected()) return false;
    final before = _attempts[key];
    final now = DateTime.now();
    if (before != null &&
        now.difference(before.last) < const Duration(minutes: 1)) {
      return false;
    }
    if (await print()) {
      _attempts.remove(key);
      return true;
    }
    if (!connected()) return false; // ternyata printernya mati
    final count = (before?.count ?? 0) + 1;
    _attempts[key] = (count: count, last: now);
    return count >= selfOrderMaxAttempts;
  }

  /// Sambung ulang printer yang putus, paling sering sekali semenit — mencoba
  /// printer yang mati memakan waktu belasan detik.
  Future<void> _reconnect(
      PrinterController? receipt, LabelPrinterController? label) async {
    // Status printer struk tidak dicek ulang di sini: pengecekannya mengirim
    // karakter ke printer (lihat printer_bridge_mobile.dart). Bila ternyata
    // putus, ketahuan & disambungkan saat hendak mencetak.
    await label?.refreshConnection();
    final receiptOff =
        receipt != null && !_ref.read(printerControllerProvider).connected;
    final labelOff =
        label != null && !_ref.read(labelPrinterControllerProvider).connected;
    if (!receiptOff && !labelOff) return;
    final last = _lastReconnect;
    if (last != null &&
        DateTime.now().difference(last) < const Duration(minutes: 1)) {
      return;
    }
    if (receiptOff) await receipt.reconnectSaved();
    if (labelOff) await label.reconnectSaved();
    _lastReconnect = DateTime.now();
  }

  Future<void> _loadLog() async {
    if (_receiptDone != null) return;
    final raw = await _ref.read(selfOrderPrintLogProvider).read();
    List<String> ids(Object? v) =>
        v is List ? v.map((e) => e.toString()).toList() : <String>[];
    Object? json;
    try {
      json = raw == null ? null : jsonDecode(raw);
    } on FormatException {
      json = null;
    }
    _firstRun = json is! Map;
    _labelDone = ids(json is Map ? json['label'] : null);
    _receiptDone = ids(json is Map ? json['receipt'] : null);
  }

  // Cukup 300 terakhir; daftar yang diperiksa tiap putaran maksimal 50.
  void _markDone(List<String> list, String id) {
    if (list.contains(id)) return;
    list.add(id);
    if (list.length > 300) list.removeAt(0);
  }

  Future<void> _saveLog() async {
    try {
      await _ref.read(selfOrderPrintLogProvider).write(
          jsonEncode({'receipt': _receiptDone, 'label': _labelDone}));
    } catch (_) {}
  }
}

const _screen = MethodChannel('rehat/screen');

/// Menjalankan [SelfOrderPrint] selama admin login di aplikasi kasir Android.
final selfOrderPrintProvider = Provider<void>((ref) {
  if (!ref.watch(isAdminProvider)) return;
  if (!ref.read(printerControllerProvider).supported &&
      !ref.read(labelPrinterControllerProvider).supported) {
    return;
  }
  final job = SelfOrderPrint(ref);
  final timer =
      Timer.periodic(const Duration(seconds: 10), (_) => job.tick());
  ref.listen<bool>(appForegroundProvider, (_, foreground) {
    if (foreground) job.tick();
  });

  // Layar yang mati menghentikan pengecekan, jadi jaga tetap menyala selama
  // ada printer yang tersambung.
  void keepOn(bool on) =>
      _screen.invokeMethod<void>('keepOn', on).catchError((Object _) {});
  void sync() => keepOn(ref.read(printerControllerProvider).connected ||
      ref.read(labelPrinterControllerProvider).connected);
  ref.listen(printerControllerProvider.select((s) => s.connected),
      (_, __) => sync());
  ref.listen(labelPrinterControllerProvider.select((s) => s.connected),
      (_, __) => sync());
  sync();

  ref.onDispose(() {
    timer.cancel();
    keepOn(false);
  });
  job.tick();
});
