import 'dart:convert';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/secure_storage.dart';
import '../../../core/utils/formatters.dart';

/// Penghitung stiker cup ("rehat-01", "rehat-02", …), naik satu tiap cup dan
/// mulai lagi dari 1 setiap hari (WIB). Terpisah dari nomor antrian pesanan.
///
/// Nomornya mengikuti item keberapa hari ini menurut SERVER
/// (`OrderModel.firstItemNumber`), jadi pesanan yang tak dicetak ikut
/// terhitung. Bila server tak mengirimnya, HP ini melanjutkan dari nomor
/// terakhir yang diketahuinya; pesanan yang sama tetap mendapat nomor sama.
class CupCounter {
  static const _key = 'cup_counter_v1';

  String _day = '';
  int _last = 0;
  Map<String, List<int>> _orders = {}; // id → [nomor pertama, jumlah cup]
  bool _loaded = false;

  /// Nomor pertama untuk [cups] stiker milik pesanan [orderId].
  Future<int> reserve(String orderId, int cups,
      {int? serverFirst, DateTime? now}) async {
    if (!_loaded) await _load();
    final day = Formatters.toWib(now ?? DateTime.now())
        .toIso8601String()
        .substring(0, 10);
    if (day != _day) {
      _day = day;
      _last = 0;
      _orders = {};
    }
    final before = _orders[orderId];
    if (serverFirst == null && before != null && before[1] == cups) {
      return before[0];
    }
    final first = serverFirst ?? _last + 1;
    _last = max(_last, first + cups - 1);
    _orders[orderId] = [first, cups];
    try {
      await appSecureStorage.write(
          key: _key,
          value: jsonEncode({'day': _day, 'last': _last, 'orders': _orders}));
    } catch (_) {} // tetap terhitung di memori
    return first;
  }

  Future<void> _load() async {
    try {
      final raw = await appSecureStorage.read(key: _key);
      if (raw != null) {
        final json = jsonDecode(raw) as Map<String, dynamic>;
        final orders = (json['orders'] as Map).map(
            (id, v) => MapEntry(id.toString(), (v as List).cast<int>()));
        _last = json['last'] as int;
        _orders = orders;
        _day = json['day'] as String;
      }
    } catch (_) {
      // Catatan rusak / penyimpanan gagal → mulai dari 1, jangan batal cetak.
    }
    _loaded = true;
  }
}

final cupCounterProvider = Provider<CupCounter>((ref) => CupCounter());
