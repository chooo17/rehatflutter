import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:image/image.dart' as img;

import 'cup_label.dart';

/// Ukuran satu stiker (tanpa kertas alas). Ganti di sini bila rol berganti;
/// tata letak di bawah disetel untuk ukuran ini, jadi cek ulang hasilnya.
const int cupLabelWidthMm = 55;
const int cupLabelHeightMm = 40;

/// Ukuran gambar pada 8 titik/mm (203 dpi, printer B3S).
const int cupLabelWidth = cupLabelWidthMm * 8;
const int cupLabelHeight = cupLabelHeightMm * 8;

const _black = Color(0xFF000000);
const _white = Color(0xFFFFFFFF);

/// Tepi kosong ±2,5mm: posisi stiker di printer bisa bergeser sedikit.
const double _marginX = 20;
const double _marginY = 20;
const double _contentWidth = cupLabelWidth - _marginX * 2;

/// Gambar satu stiker cup sebagai PNG hitam-putih murni.
///
/// Digambar sendiri (bukan elemen teks SDK Niimbot) karena SDK MENOLAK mencetak
/// bila ada teks yang tak muat. Di sini teks panjang dikecilkan lalu dipotong
/// dengan "…", jadi stiker selalu keluar.
Future<Uint8List> renderCupLabel(CupLabel label) async {
  final logo = await _loadLogo();
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..drawColor(_white, BlendMode.src);

  // ── Atas: logo kiri, nomor cup + tipe pesanan kanan ──
  const logoHeight = 84.0;
  final logoWidth = logoHeight * logo.width / logo.height;
  canvas.drawImageRect(
    logo,
    Rect.fromLTWH(0, 0, logo.width.toDouble(), logo.height.toDouble()),
    Rect.fromLTWH(_marginX, _marginY, logoWidth, logoHeight),
    Paint()..filterQuality = FilterQuality.medium,
  );
  logo.dispose();

  final headWidth = _contentWidth - logoWidth - 14;
  final head = [
    _fit(label.number, headWidth, max: 54, min: 24, weight: 800),
    _fit(label.orderType, headWidth, max: 26, min: 18, weight: 600),
  ];
  var y = _marginY +
      (logoHeight - head.fold<double>(0, (sum, p) => sum + p.height)) / 2;
  for (final p in head) {
    p.paint(canvas, Offset(cupLabelWidth - _marginX - p.width, y));
    y += p.height;
  }

  // ── Bawah: nama pelanggan kiri; antrian pesanan + urutan cup kanan ──
  final cup = '${label.index}/${label.total}';
  final count = _fit(
      label.queue.isEmpty ? cup : '${label.queue} · $cup', 190,
      max: 26, min: 18, weight: 800);
  final customer = _fit(label.customer, _contentWidth - count.width - 14,
      max: 27, min: 20, weight: 600);
  const footBottom = cupLabelHeight - _marginY;
  final footTop = footBottom -
      (customer.height > count.height ? customer.height : count.height);
  customer.paint(canvas, Offset(_marginX, footBottom - customer.height));
  count.paint(
      canvas,
      Offset(cupLabelWidth - _marginX - count.width,
          footBottom - count.height));

  // ── Tengah: menu, opsi, catatan ──
  final notes = label.notes.replaceAll(RegExp(r'\s+'), ' ').trim();
  const bodyTop = _marginY + logoHeight + 6;
  final bodyHeight = footTop - 6 - bodyTop;
  // Satu baris selama hurufnya masih besar; nama panjang baru dua baris.
  var menu = _fit(label.menu, _contentWidth, max: 34, min: 28, weight: 800);
  if (menu.didExceedMaxLines) {
    menu = _fit(label.menu, _contentWidth,
        max: 30,
        min: 26,
        maxLines: 2,
        weight: 800,
        maxHeight: notes.isEmpty ? 100 : 70);
  }
  final options = label.options.isEmpty
      ? null
      : _fit(label.options, _contentWidth, max: 25, min: 18, weight: 600);

  const optionGap = 4.0;
  var used =
      menu.height + (options == null ? 0 : optionGap + options.height);
  TextPainter? note;
  const notePadX = 10.0, notePadY = 3.0, noteGap = 10.0;
  if (notes.isNotEmpty) {
    final text = 'Catatan: $notes';
    const width = _contentWidth - notePadX * 2;
    note = _fit(text, width, max: 24, min: 21, weight: 700, color: _white);
    if (note.didExceedMaxLines) {
      note = _fit(text, width,
          max: 22,
          min: 17,
          maxLines: 3,
          weight: 700,
          color: _white,
          maxHeight: bodyHeight - used - noteGap - notePadY * 2);
    }
    used += noteGap + note.height + notePadY * 2;
  }

  y = bodyTop + (bodyHeight - used) / 2;
  menu.paint(canvas, Offset(_marginX, y));
  y += menu.height;
  if (options != null) {
    y += optionGap;
    options.paint(canvas, Offset(_marginX, y));
    y += options.height;
  }
  if (note != null) {
    y += noteGap;
    // Putih di atas hitam: catatan paling mudah terlewat oleh barista.
    canvas.drawRect(
        Rect.fromLTWH(_marginX, y, _contentWidth, note.height + notePadY * 2),
        Paint()..color = _black);
    note.paint(canvas, Offset(_marginX + notePadX, y + notePadY));
  }

  final picture = recorder.endRecording();
  final image = await picture.toImage(cupLabelWidth, cupLabelHeight);
  picture.dispose();
  final rgba = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
  image.dispose();

  // Printer thermal hanya mengenal hitam/putih; ambang ditentukan di sini
  // supaya hasilnya tidak bergantung pada SDK.
  final mono = img.Image(
      width: cupLabelWidth, height: cupLabelHeight, numChannels: 3);
  for (final pixel in mono) {
    final red = rgba.getUint8((pixel.y * cupLabelWidth + pixel.x) * 4);
    final v = red < 140 ? 0 : 255;
    pixel.setRgb(v, v, v);
  }
  return img.encodePng(mono);
}

Future<ui.Image> _loadLogo() async {
  final data = await rootBundle.load('assets/brand/logo-stiker.png');
  final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
  final frame = await codec.getNextFrame();
  codec.dispose();
  return frame.image;
}

/// Teks dengan ukuran terbesar yang muat dalam [width], [maxLines], dan
/// [maxHeight]. Bila pada [min] masih tak muat, dipotong dengan "…".
TextPainter _fit(
  String text,
  double width, {
  required double max,
  required double min,
  required int weight,
  int maxLines = 1,
  double maxHeight = double.infinity,
  Color color = _black,
}) {
  TextPainter layout(double size, int lines) => TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontFamily: 'Archivo',
            fontSize: size,
            height: 1.12,
            color: color,
            fontWeight: FontWeight.values[weight ~/ 100 - 1],
            fontVariations: [FontVariation('wght', weight.toDouble())],
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: lines,
        ellipsis: '…',
      )..layout(maxWidth: width);

  for (var size = max; size >= min; size--) {
    final p = layout(size, maxLines);
    if (!p.didExceedMaxLines && p.height <= maxHeight) return p;
  }
  for (var lines = maxLines; lines > 1; lines--) {
    final p = layout(min, lines);
    if (p.height <= maxHeight) return p;
  }
  return layout(min, 1);
}
