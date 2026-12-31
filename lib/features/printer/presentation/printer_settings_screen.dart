import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_text_styles.dart';
import '../../../shared/widgets/neu.dart';
import '../application/label_printer_controller.dart';
import '../application/printer_controller.dart';
import '../data/printer_bridge.dart';
import '../data/receipt_template.dart';

/// (Admin) Pengaturan printer thermal Bluetooth & template struk.
class PrinterSettingsScreen extends ConsumerStatefulWidget {
  const PrinterSettingsScreen({super.key});

  @override
  ConsumerState<PrinterSettingsScreen> createState() =>
      _PrinterSettingsScreenState();
}

class _PrinterSettingsScreenState
    extends ConsumerState<PrinterSettingsScreen> {
  final _templateCtrl = TextEditingController();
  bool _templateLoaded = false;

  @override
  void initState() {
    super.initState();
    // Status koneksi bisa sudah basi sejak terakhir dilihat — periksa ulang
    // saat layar dibuka supaya badge "Tersambung" dan tombol "Tes Cetak"
    // mencerminkan keadaan printer yang sebenarnya.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(printerControllerProvider.notifier).refreshConnection();
      ref.read(labelPrinterControllerProvider.notifier).refreshConnection();
    });
  }

  @override
  void dispose() {
    _templateCtrl.dispose();
    super.dispose();
  }

  void _snack(String msg) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _pickPrinter() async {
    final ctrl = ref.read(printerControllerProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Mencari printer ter-pairing…')));
    final list = await ctrl.listPaired();
    if (!mounted) return;
    if (list.isEmpty) {
      _snack('Tak ada printer ter-pairing. Pairing dulu di Pengaturan Bluetooth HP.');
      return;
    }
    final chosen =
        await _choosePrinter('Pilih Printer', list, Icons.print_rounded);
    if (chosen == null) return;
    final ok = await ctrl.connectTo(chosen);
    if (!mounted) return;
    _snack(ok ? 'Tersambung ke ${chosen.name}' : 'Gagal menyambung printer.');
  }

  Future<void> _testPrint() async {
    final ctrl = ref.read(printerControllerProvider.notifier);
    final ok = await ctrl.printRaw(
        '#REHAT COFFEEHOUSE\n@Tes cetak struk\n--------------------------------\nJika ini tercetak, printer siap!\n');
    if (!mounted) return;
    _snack(ok ? 'Tes cetak terkirim.' : 'Gagal mencetak. Cek koneksi printer.');
  }

  Future<void> _pickLabelPrinter() async {
    final ctrl = ref.read(labelPrinterControllerProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(
          content: Text('Mencari printer Niimbot… pastikan printer menyala.')));
    final list = await ctrl.scan();
    if (!mounted) return;
    if (list.isEmpty) {
      _snack('Printer Niimbot B3S tak ditemukan. Nyalakan printer, aktifkan '
          'Bluetooth & izin Perangkat Sekitar, lalu coba lagi.');
      return;
    }
    final chosen = await _choosePrinter('Pilih Printer Label', list,
        Icons.label_outline_rounded);
    if (chosen == null) return;
    final ok = await ctrl.connectTo(chosen);
    if (!mounted) return;
    _snack(ok ? 'Printer label tersambung: ${chosen.name}'
        : 'Gagal menyambung printer label.');
  }

  Future<void> _testLabel() async {
    final ok =
        await ref.read(labelPrinterControllerProvider.notifier).printTest();
    if (!mounted) return;
    _snack(ok ? 'Tes stiker terkirim.' : 'Gagal mencetak stiker. Cek printer label.');
  }

  Future<BtPrinter?> _choosePrinter(
      String title, List<BtPrinter> list, IconData icon) {
    return showModalBottomSheet<BtPrinter>(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
              child: Text(title, style: AppTextStyles.titleLarge),
            ),
            for (final p in list)
              ListTile(
                leading: Icon(icon, color: AppColors.amberDark),
                title: Text(p.name.isEmpty ? '(tanpa nama)' : p.name,
                    style: AppTextStyles.bodyLarge),
                subtitle: Text(p.address, style: AppTextStyles.caption),
                onTap: () => Navigator.pop(sheetCtx, p),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Future<void> _pickLogo() async {
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 800,
      imageQuality: 90,
    );
    if (picked == null) return;
    try {
      final bytes = await picked.readAsBytes();
      await ref.read(receiptLogoProvider.notifier).save(bytes);
      if (mounted) _snack('Logo struk disimpan.');
    } catch (_) {
      if (mounted) _snack('Gagal menyimpan logo.');
    }
  }

  Future<void> _saveTemplate() async {
    await ref
        .read(receiptTemplateProvider.notifier)
        .save(_templateCtrl.text);
    if (!mounted) return;
    _snack('Template struk disimpan.');
  }

  Future<void> _resetTemplate() async {
    await ref.read(receiptTemplateProvider.notifier).resetToDefault();
    _templateCtrl.text = defaultReceiptTemplate;
    if (!mounted) return;
    _snack('Template dikembalikan ke bawaan.');
  }

  @override
  Widget build(BuildContext context) {
    final printer = ref.watch(printerControllerProvider);
    final templateAsync = ref.watch(receiptTemplateProvider);
    // Isi editor sekali saat template pertama termuat.
    templateAsync.whenData((t) {
      if (!_templateLoaded) {
        _templateCtrl.text = t;
        _templateLoaded = true;
      }
    });

    return Scaffold(
      appBar: AppBar(title: const Text('Printer & Struk')),
      body: !printer.supported
          ? _UnsupportedNote()
          : ListView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
              children: [
                // ── Koneksi printer ──
                Text('Printer Struk (58mm)', style: AppTextStyles.titleMedium),
                const SizedBox(height: 10),
                NeuCard(
                  padding: const EdgeInsets.all(16),
                  radius: 18,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            printer.connected
                                ? Icons.print_rounded
                                : Icons.print_disabled_rounded,
                            color: printer.connected
                                ? AppColors.success
                                : AppColors.textSecondary,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              printer.connected
                                  ? 'Tersambung: ${printer.deviceName ?? printer.address ?? "-"}'
                                  : 'Belum tersambung',
                              style: AppTextStyles.bodyMedium,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: NeuButton(
                              expand: true,
                              accent: true,
                              onPressed:
                                  printer.busy ? null : _pickPrinter,
                              child: Text('Pilih & Sambungkan',
                                  style: AppTextStyles.button
                                      .copyWith(color: Colors.white)),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: NeuButton(
                              expand: true,
                              onPressed:
                                  printer.connected ? _testPrint : null,
                              child: Text('Tes Cetak',
                                  style: AppTextStyles.button.copyWith(
                                      color: printer.connected
                                          ? AppColors.textPrimary
                                          : AppColors.textSecondary)),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                // ── Printer label (Niimbot B3S) ──
                Text('Printer Label (Niimbot B3S)',
                    style: AppTextStyles.titleMedium),
                const SizedBox(height: 6),
                Text(
                    'Stiker 55×40mm, satu per cup: logo, no. antrian, menu, '
                    'opsi, catatan, nama. Tercetak otomatis saat pesanan lunas.',
                    style: AppTextStyles.caption
                        .copyWith(color: AppColors.textSecondary)),
                const SizedBox(height: 10),
                _LabelPrinterCard(
                  onPick: _pickLabelPrinter,
                  onTest: _testLabel,
                ),
                const SizedBox(height: 24),
                // ── Logo struk ──
                Text('Logo Struk', style: AppTextStyles.titleMedium),
                const SizedBox(height: 6),
                Text('Dicetak di tengah paling atas nota (opsional).',
                    style: AppTextStyles.caption
                        .copyWith(color: AppColors.textSecondary)),
                const SizedBox(height: 10),
                Consumer(builder: (context, ref, _) {
                  final logo = ref.watch(receiptLogoProvider).valueOrNull;
                  return Row(
                    children: [
                      // Preview logo (latar gelap agar logo grayscale terlihat).
                      Container(
                        width: 64,
                        height: 64,
                        decoration: BoxDecoration(
                          color: AppColors.crema,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.border),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: logo != null
                            ? Image.memory(logo, fit: BoxFit.contain)
                            : Icon(Icons.image_outlined,
                                color: AppColors.textSecondary),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: NeuButton(
                          onPressed: _pickLogo,
                          child: Text(logo == null ? 'Upload Logo' : 'Ganti Logo',
                              style: AppTextStyles.button
                                  .copyWith(color: AppColors.espresso)),
                        ),
                      ),
                      if (logo != null) ...[
                        const SizedBox(width: 8),
                        IconButton(
                          onPressed: () =>
                              ref.read(receiptLogoProvider.notifier).clear(),
                          icon: const Icon(Icons.delete_outline_rounded,
                              color: AppColors.error),
                          tooltip: 'Hapus logo',
                        ),
                      ],
                    ],
                  );
                }),
                const SizedBox(height: 24),
                // ── Template struk ──
                Row(
                  children: [
                    Text('Format Struk', style: AppTextStyles.titleMedium),
                    const Spacer(),
                    TextButton(
                        onPressed: _resetTemplate,
                        child: const Text('Reset')),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Placeholder: {antrian} {tanggal} {nama} {metode} {items} {total}. '
                  'Awali baris dengan # (judul besar) atau @ (rata tengah).',
                  style: AppTextStyles.caption
                      .copyWith(color: AppColors.textSecondary),
                ),
                const SizedBox(height: 10),
                NeuInset(
                  padding: const EdgeInsets.all(12),
                  radius: 14,
                  child: TextField(
                    controller: _templateCtrl,
                    maxLines: 14,
                    style: AppTextStyles.bodyMedium
                        .copyWith(fontFamily: 'monospace'),
                    decoration: const InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      hintText: 'Template struk…',
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                NeuButton(
                  expand: true,
                  accent: true,
                  onPressed: _saveTemplate,
                  child: Text('Simpan Template',
                      style:
                          AppTextStyles.button.copyWith(color: Colors.white)),
                ),
              ],
            ),
    );
  }
}

class _LabelPrinterCard extends ConsumerWidget {
  const _LabelPrinterCard({required this.onPick, required this.onTest});

  final VoidCallback onPick;
  final VoidCallback onTest;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final label = ref.watch(labelPrinterControllerProvider);
    return NeuCard(
      padding: const EdgeInsets.all(16),
      radius: 18,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                label.connected
                    ? Icons.label_rounded
                    : Icons.label_off_outlined,
                color: label.connected
                    ? AppColors.success
                    : AppColors.textSecondary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label.busy
                      ? 'Memproses…'
                      : label.connected
                          ? 'Tersambung: ${label.deviceName ?? label.address ?? "-"}'
                          : 'Belum tersambung',
                  style: AppTextStyles.bodyMedium,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: NeuButton(
                  expand: true,
                  accent: true,
                  onPressed: label.busy ? null : onPick,
                  child: Text('Cari & Sambungkan',
                      style:
                          AppTextStyles.button.copyWith(color: Colors.white)),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: NeuButton(
                  expand: true,
                  onPressed: label.connected && !label.busy ? onTest : null,
                  child: Text('Tes Stiker',
                      style: AppTextStyles.button.copyWith(
                          color: label.connected
                              ? AppColors.textPrimary
                              : AppColors.textSecondary)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _UnsupportedNote extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.info_outline_rounded,
                size: 40, color: AppColors.textSecondary),
            const SizedBox(height: 12),
            Text('Cetak struk hanya di aplikasi Android',
                textAlign: TextAlign.center, style: AppTextStyles.titleMedium),
            const SizedBox(height: 6),
            Text(
                'Printer thermal Bluetooth tidak tersedia di versi web. '
                'Gunakan aplikasi Android untuk mencetak struk.',
                textAlign: TextAlign.center,
                style: AppTextStyles.bodyMedium
                    .copyWith(color: AppColors.textSecondary)),
          ],
        ),
      ),
    );
  }
}
