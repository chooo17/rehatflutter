import '../../../shared/models/order_model.dart';

/// Isi satu stiker cup (printer label Niimbot B3S, 55×40mm).
///
/// Satu stiker = SATU cup: pesanan 3× Kopi Susu menghasilkan 3 stiker, supaya
/// barista bisa menempel satu per cup tanpa menulis tangan.
class CupLabel {
  const CupLabel({
    required this.number,
    required this.queue,
    required this.orderType,
    required this.menu,
    required this.options,
    required this.customer,
    required this.index,
    required this.total,
    this.notes = '',
  });

  /// Nomor cup harian, mis. "rehat-07" — satu nomor per stiker, terpisah dari
  /// nomor antrian pesanan.
  final String number;

  /// Nomor antrian pesanan (kosong bila belum dibayar), dicetak kecil supaya
  /// cup bisa dicocokkan dengan nota.
  final String queue;

  /// Label tipe pesanan, mis. "Dine-in" / "Self Order · Delivery".
  final String orderType;
  final String menu;

  /// Ringkasan opsi, mis. "Reguler · Dingin · Gula 50%". Bisa kosong.
  final String options;

  /// Nama pelanggan (+ nomor meja bila ada).
  final String customer;

  /// Urutan cup dalam pesanan (1-based) & jumlah cup seluruhnya.
  final int index;
  final int total;

  /// Catatan pelanggan untuk barista. Milik PESANAN (bukan per item), jadi
  /// sama di semua cup. Kosong bila tak ada.
  final String notes;
}

/// Jumlah stiker maksimum per pesanan — pengaman agar salah input kuantitas
/// (mis. 100) tidak menghabiskan satu rol stiker.
const int maxCupLabelsPerOrder = 30;

/// "rehat-07", "rehat-128".
String cupNumber(int n) => 'rehat-${n.toString().padLeft(2, '0')}';

/// Pecah pesanan menjadi stiker per cup (urut sesuai item pesanan).
/// Item yang dikecualikan server (`printsLabel` false) dilewati.
/// Dibatasi [maxCupLabelsPerOrder]. [firstNumber] = nomor cup stiker pertama.
List<CupLabel> buildCupLabels(OrderModel order, {int firstNumber = 1}) {
  final items = order.items.where((i) => i.printsLabel);
  final cups = items.fold<int>(
      0, (sum, i) => sum + (i.quantity > 0 ? i.quantity : 0));
  final total = cups > maxCupLabelsPerOrder ? maxCupLabelsPerOrder : cups;
  var customer = order.customerName.trim().isEmpty
      ? 'Pelanggan'
      : order.customerName.trim();
  if (order.tableNumber != null) customer = '$customer (Meja ${order.tableNumber})';

  final labels = <CupLabel>[];
  for (final item in items) {
    for (var q = 0; q < item.quantity; q++) {
      if (labels.length >= total) return labels;
      labels.add(CupLabel(
        number: cupNumber(firstNumber + labels.length),
        queue: order.queueNumber,
        orderType: order.isSelfOrder
            ? 'Self Order · ${order.orderType.label}'
            : order.orderType.label,
        menu: item.name,
        options: item.customizationSummary,
        customer: customer,
        index: labels.length + 1,
        total: total,
        notes: order.notes.trim(),
      ));
    }
  }
  return labels;
}
