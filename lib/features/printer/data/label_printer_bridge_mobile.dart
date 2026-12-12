import 'dart:async';

import 'package:niimbot_print/niimbot_print.dart';

import 'cup_label.dart';
import 'label_printer_types.dart';
import 'printer_types.dart';

/// Implementasi nyata (Android) memakai plugin `niimbot_print` (SDK resmi
/// Niimbot, B3S didukung). Plugin meminta izin Bluetooth sendiri saat
/// memindai/menyambung/mencetak.
class _NiimbotBridge implements LabelPrinterBridge {
  final NiimbotPrint _niimbot = NiimbotPrint();

  /// Stiker 50×30mm, teks rata tengah. Ukuran teks dipilih otomatis (auto-fit)
  /// dengan hierarki: nama menu terbesar, baris lain sedikit lebih kecil.
  static const _layout = NiimbotLabelLayout(
    size: NiimbotLabelSize.mm50x30,
    padding: 2,
    textSpacing: 0.5,
  );

  @override
  bool get supported => true;

  @override
  Future<List<BtPrinter>> scan() async {
    try {
      final devices = await _niimbot.onStartScan(
        scanDuration: const Duration(seconds: 6),
        whiteListDevices: const [NiimbotModelEnum.b3s],
      );
      return devices
          .where((d) => (d.deviceHardwareAddress ?? '').isNotEmpty)
          .map((d) => BtPrinter(d.deviceName ?? '', d.deviceHardwareAddress!))
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<bool> connect(BtPrinter printer) async {
    final done = Completer<bool>();
    try {
      await _niimbot.onStartConnect(
        model: BlueDeviceInfoModel(
          deviceName: printer.name,
          deviceHardwareAddress: printer.address,
        ),
        onResult: (ok, _) {
          if (!done.isCompleted) done.complete(ok);
        },
      );
    } catch (_) {
      if (!done.isCompleted) done.complete(false);
    }
    return done.future
        .timeout(const Duration(seconds: 20), onTimeout: () => false);
  }

  @override
  Future<bool> connected() async {
    try {
      return await _niimbot.isConnected();
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> disconnect() async {
    try {
      await _niimbot.onDisconnect();
    } catch (_) {}
  }

  @override
  Future<bool> printLabel(CupLabel label) async {
    final lines = label.lines;
    final elements = <NiimbotPrintElement>[
      for (var i = 0; i < lines.length; i++)
        PrintLabelModel(
          text: lines[i],
          // Baris ke-2 = nama menu (terpenting bagi barista) → terbesar & tebal.
          style: i <= 1 ? NiimbotFontStyle.bold : NiimbotFontStyle.normal,
          sizing: NiimbotTextSizing.autoFit(
            minFontSize: 6,
            maxFontSize: 16,
            maxLines: i == 1 ? 2 : 1,
            fontSizeOffset: i == 1 ? 0 : -3,
          ),
        ),
    ];
    final done = Completer<bool>();
    try {
      await _niimbot.onStartPrint(
        layout: _layout,
        elements: elements,
        onResult: (ok, _) {
          if (!done.isCompleted) done.complete(ok);
        },
      );
    } catch (_) {
      if (!done.isCompleted) done.complete(false);
    }
    return done.future
        .timeout(const Duration(seconds: 30), onTimeout: () => false);
  }
}

LabelPrinterBridge createBridge() => _NiimbotBridge();
