import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:rehat_app/features/printer/data/cup_label.dart';
import 'package:rehat_app/features/printer/data/cup_label_image.dart';

CupLabel _label({
  String number = 'rehat-07',
  String queue = 'RHT-7',
  String type = 'Dine-in',
  String menu = 'Kopi Susu Kerabat',
  String options = 'Reguler · Dingin · Gula 50%',
  String customer = 'Budi (Meja 5)',
  String notes = '',
  int index = 1,
  int total = 2,
}) =>
    CupLabel(
      number: number,
      queue: queue,
      orderType: type,
      menu: menu,
      options: options,
      customer: customer,
      index: index,
      total: total,
      notes: notes,
    );

final _long = 'es sedikit, gula dipisah, tolong sedotan kertas ' * 6;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final font = FontLoader('Archivo')
      ..addFont(rootBundle.load('assets/fonts/Archivo.ttf'));
    await font.load();
  });

  final cases = <String, CupLabel>{
    'biasa': _label(),
    'catatan': _label(notes: 'es sedikit, tanpa sedotan'),
    'tanpa-opsi': _label(
        type: 'Delivery', menu: 'Fudgy Brownies', options: '', customer: 'Sari',
        total: 1),
    'self-order': _label(
        queue: 'RHT-128', type: 'Self Order · Bawa Pulang', customer: 'Sari'),
    'tanpa-antrian': _label(queue: '', type: 'Bawa Pulang'),
    'serba-panjang': _label(
      number: 'rehat-1288',
      queue: 'RHT-1288',
      type: 'Bawa Pulang',
      menu: 'Kopi Susu Gula Aren Spesial Kerabat Rehat Ukuran Besar Sekali',
      options: 'Reguler · Dingin · Tanpa gula',
      customer: 'Muhammad Rizky Ramadhan Putra Wijaya Kusuma Negara (Meja 12)',
      notes: _long,
      index: 30,
      total: 30,
    ),
  };

  for (final MapEntry(key: name, value: label) in cases.entries) {
    testWidgets('stiker "$name": hitam-putih, tepi kosong', (tester) async {
      final png = (await tester.runAsync(() => renderCupLabel(label)))!;
      final dir = Platform.environment['CUP_LABEL_OUT'];
      if (dir != null) File('$dir/$name.png').writeAsBytesSync(png);

      final image = img.decodePng(png)!;
      expect((image.width, image.height), (cupLabelWidth, cupLabelHeight));
      for (final p in image) {
        expect(p.r == 0 || p.r == 255, isTrue);
        final edge = p.x < 14 ||
            p.y < 12 ||
            p.x >= cupLabelWidth - 14 ||
            p.y >= cupLabelHeight - 12;
        if (edge) expect(p.r, 255, reason: 'tinta di tepi ${p.x},${p.y}');
      }
    });
  }

  testWidgets('catatan menambah kotak hitam; tanpa catatan tidak ada',
      (tester) async {
    bool hasBar(img.Image im) => List.generate(im.height, (y) => y).any((y) =>
        List.generate(300, (x) => im.getPixel(x + 20, y).r)
            .where((r) => r == 0)
            .length >
        250);
    Future<img.Image> draw(CupLabel l) async =>
        img.decodePng((await tester.runAsync(() => renderCupLabel(l)))!)!;

    expect(hasBar(await draw(cases['biasa']!)), isFalse);
    expect(hasBar(await draw(cases['catatan']!)), isTrue);
    expect(hasBar(await draw(cases['serba-panjang']!)), isTrue);
  });
}
