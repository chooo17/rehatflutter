import 'cup_label.dart';
import 'printer_types.dart';

/// Abstraksi printer LABEL (Niimbot B3S, stiker 50×30mm). Terpisah dari
/// [PrinterBridge] (struk ESC/POS 58mm) karena protokolnya beda total: Niimbot
/// tidak paham ESC/POS. Implementasi nyata hanya di Android
/// (label_printer_bridge_mobile.dart); di web memakai stub no-op.
abstract class LabelPrinterBridge {
  /// `false` di web / platform tanpa dukungan.
  bool get supported;

  /// Pindai printer Niimbot di sekitar (minta izin Bluetooth bila perlu).
  Future<List<BtPrinter>> scan();

  /// Sambungkan ke printer berdasarkan alamat MAC.
  Future<bool> connect(BtPrinter printer);

  /// Status koneksi saat ini.
  Future<bool> connected();

  /// Putuskan koneksi.
  Future<void> disconnect();

  /// Cetak SATU stiker. `true` bila printer melaporkan berhasil.
  Future<bool> printLabel(CupLabel label);
}
