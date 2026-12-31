import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/models/order_model.dart';
import '../../order/data/order_repository.dart';
import 'label_printer_controller.dart';
import 'printer_controller.dart';

/// Auto-cetak pesanan yang baru lunas di HP kasir ini.
///
/// Provider (bukan fungsi ber-`WidgetRef`) karena layar pemanggil sering sudah
/// hilang saat detail pesanan selesai diambil — mis. keranjang yang kosong
/// setelah bayar tunai — dan `ref` milik widget itu tak boleh dipakai lagi.
/// Ambil objek ini SEBELUM `await` pertama.
class AutoPrinter {
  AutoPrinter(this._ref);

  final Ref _ref;

  /// Cetak struk lalu stiker cup, masing-masing sekali per pesanan. Printer
  /// tersimpan yang putus disambungkan dulu.
  ///
  /// Mengembalikan pesan untuk kasir bila ada yang gagal; `null` bila beres
  /// atau HP ini memang tak memakai printer.
  Future<String?> printPaid(String orderId) async {
    final receipt = _ref.read(printerControllerProvider.notifier);
    final label = _ref.read(labelPrinterControllerProvider.notifier);
    var hasReceipt = false, hasLabel = false;
    try {
      hasReceipt = await receipt.hasSavedPrinter();
      hasLabel = await label.hasSavedPrinter();
    } catch (_) {}
    if (!hasReceipt && !hasLabel) return null;

    final OrderModel order;
    try {
      order = await _ref.read(orderRepositoryProvider).fetchDetailAdmin(orderId);
    } catch (_) {
      return 'Belum tercetak: data pesanan gagal diambil. '
          'Cetak dari detail pesanan.';
    }
    // Struk lebih dulu supaya dua koneksi Bluetooth tidak berebut.
    final failed = [
      if (hasReceipt && !await _try(() => receipt.autoPrintOnce(order))) 'Nota',
      if (hasLabel && !await _try(() => label.autoPrintOnce(order))) 'Label',
    ];
    if (failed.isEmpty) return null;
    return '${failed.join(' & ')} belum tercetak. Cek printernya, lalu cetak '
        'dari detail pesanan.';
  }

  Future<bool> _try(Future<bool> Function() print) async {
    try {
      return await print();
    } catch (_) {
      return false;
    }
  }
}

final autoPrinterProvider = Provider<AutoPrinter>((ref) => AutoPrinter(ref));
