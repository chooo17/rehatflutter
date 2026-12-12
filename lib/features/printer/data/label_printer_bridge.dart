import 'label_printer_bridge_stub.dart'
    if (dart.library.io) 'label_printer_bridge_mobile.dart' as impl;
import 'label_printer_types.dart';

export 'cup_label.dart';
export 'label_printer_types.dart';
export 'printer_types.dart';

/// Membuat implementasi printer label sesuai platform: Android nyata, lainnya no-op.
LabelPrinterBridge createLabelPrinterBridge() => impl.createBridge();
