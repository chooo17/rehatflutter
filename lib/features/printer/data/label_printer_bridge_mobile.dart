import 'dart:async';

import 'package:niimbot_print/niimbot_print.dart';

import 'cup_label.dart';
import 'cup_label_image.dart';
import 'label_printer_types.dart';
import 'printer_types.dart';

/// Implementasi nyata (Android) memakai plugin `niimbot_print` (SDK resmi
/// Niimbot, B3S didukung). Plugin meminta izin Bluetooth sendiri saat
/// memindai/menyambung/mencetak.
class _NiimbotBridge implements LabelPrinterBridge {
  final NiimbotPrint _niimbot = NiimbotPrint();

  static const _layout = NiimbotLabelLayout(
    size: NiimbotLabelSize(
      width: cupLabelWidthMm * 1.0,
      height: cupLabelHeightMm * 1.0,
    ),
    padding: 0,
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
    final done = Completer<bool>();
    try {
      final png = await renderCupLabel(label);
      await _niimbot.onStartPrint(
        layout: _layout,
        elements: [
          NiimbotImageElement.bytes(
            bytes: png,
            frame: const NiimbotRect(
              x: 0,
              y: 0,
              width: cupLabelWidthMm * 1.0,
              height: cupLabelHeightMm * 1.0,
            ),
          ),
        ],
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
