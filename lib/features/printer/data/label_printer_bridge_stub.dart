import 'cup_label.dart';
import 'label_printer_types.dart';
import 'printer_types.dart';

/// Implementasi kosong untuk web / platform tanpa printer label.
class _StubLabelBridge implements LabelPrinterBridge {
  @override
  bool get supported => false;

  @override
  Future<List<BtPrinter>> scan() async => const [];

  @override
  Future<bool> connect(BtPrinter printer) async => false;

  @override
  Future<bool> connected() async => false;

  @override
  Future<void> disconnect() async {}

  @override
  Future<bool> printLabel(CupLabel label) async => false;
}

LabelPrinterBridge createBridge() => _StubLabelBridge();
