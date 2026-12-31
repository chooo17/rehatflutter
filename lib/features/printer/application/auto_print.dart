import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/models/order_model.dart';
import 'label_printer_controller.dart';
import 'printer_controller.dart';

/// Ada printer (struk ATAU label) yang sedang tersambung di perangkat ini.
bool anyPrinterConnected(WidgetRef ref) =>
    ref.read(printerControllerProvider).connected ||
    ref.read(labelPrinterControllerProvider).connected;

/// Ada dukungan printer di platform ini (Android). `false` di web.
bool anyPrinterSupported(WidgetRef ref) =>
    ref.read(printerControllerProvider).supported ||
    ref.read(labelPrinterControllerProvider).supported;

/// Auto-cetak saat pesanan lunas: struk 58mm lalu stiker cup Niimbot. Masing-
/// masing hanya jalan bila printernya tersambung & belum pernah mencetak
/// pesanan ini (dedupe per controller).
///
/// Future selesai begitu STRUK selesai. Stiker menyusul di latar (tidak
/// di-await): satu stiker butuh beberapa detik, dan pesanan 5 cup tidak boleh
/// menahan layar kasir selama itu. Struk lebih dulu supaya dua koneksi
/// Bluetooth tidak berebut di saat yang sama.
Future<void> autoPrintPaidOrder(WidgetRef ref, OrderModel order) async {
  // Ambil notifier SEBELUM await: widget pemanggil bisa sudah dibuang
  // (dialog ditutup) saat struk selesai, dan `ref` lalu tak boleh dipakai.
  final receipt = ref.read(printerControllerProvider.notifier);
  final label = ref.read(labelPrinterControllerProvider.notifier);
  try {
    await receipt.autoPrintOnce(order);
  } catch (_) {}
  unawaited(label.autoPrintOnce(order).catchError((Object _) => false));
}
