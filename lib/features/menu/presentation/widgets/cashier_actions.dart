import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_text_styles.dart';
import '../../../../core/router/route_names.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../shared/models/order_model.dart';
import '../../../../shared/widgets/neu.dart';
import '../../../order/application/checkout_controller.dart';
import '../../../printer/application/auto_print.dart';
import '../../application/cart_controller.dart';
import '../../application/cashier_controller.dart';

/// Aksi kasir (admin) untuk isi keranjang saat ini: pilih tipe pesanan, nama
/// pelanggan, lalu bayar **Tunai**, **QRIS**, atau **Simpan (Bayar Nanti)**.
/// Dipakai di side cart tab Menu maupun layar Keranjang.
class CashierActions extends ConsumerStatefulWidget {
  const CashierActions({super.key});

  @override
  ConsumerState<CashierActions> createState() => _CashierActionsState();
}

class _CashierActionsState extends ConsumerState<CashierActions> {
  final _nameController = TextEditingController();
  OrderType _orderType = OrderType.dineIn;
  String? _nameError;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _submit(CashierPayMode mode) async {
    final items = ref.read(cartControllerProvider);
    final submitting = ref.read(cashierControllerProvider).isSubmitting;
    if (items.isEmpty || submitting) return;
    // Diambil sebelum await: di HP, panel ini hilang begitu keranjang kosong.
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context, rootNavigator: true);
    final printer = ref.read(autoPrinterProvider);
    // Nama pelanggan WAJIB — dipakai di struk, notifikasi, & pengumuman grup.
    if (_nameController.text.trim().length < 2) {
      setState(() => _nameError = 'Nama pelanggan wajib diisi');
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
            const SnackBar(content: Text('Isi nama pelanggan dulu ya.')));
      return;
    }
    setState(() => _nameError = null);

    // Pembuatan pesanan + potong saldo (dgn penjaga anti-pesanan-ganda) hidup
    // di CashierController agar teruji unit — widget hanya mengurus UI.
    final result = await ref.read(cashierControllerProvider.notifier).submit(
          mode: mode,
          customerName: _nameController.text,
          orderType: _orderType,
        );
    if (!mounted) return;
    if (result == null) {
      final err = ref.read(cashierControllerProvider).errorMessage ??
          'Gagal membuat pesanan. Coba lagi.';
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(err)));
      return;
    }

    _nameController.clear();
    if (mode == CashierPayMode.qris) {
      // Tampilkan QR (SNAP) + polling status di layar konfirmasi.
      ref.read(lastCheckoutResultProvider.notifier).state = result;
      context.pushNamed(RouteNames.confirmation, extra: result);
    } else {
      // Tunai / Saldo (lunas) → auto-cetak struk bila printer siap.
      final paid = mode == CashierPayMode.cash || mode == CashierPayMode.balance;
      if (paid) {
        // Tidak di-await: kasir tak perlu menunggu printer selesai.
        unawaited(printer.printPaid(result.orderId).then((problem) {
          if (problem == null || !messenger.mounted) return;
          messenger
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(
                content: Text(problem), duration: const Duration(seconds: 8)));
        }));
      }
      await _showResult(navigator.context, result, paid: paid);
    }
  }

  Future<void> _showResult(BuildContext context, CheckoutResult r,
      {required bool paid}) async {
    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                  color: paid ? AppColors.success : AppColors.amberDark,
                  shape: BoxShape.circle),
              child: Icon(
                  paid ? Icons.check_rounded : Icons.bookmark_added_rounded,
                  color: Colors.white,
                  size: 40),
            ),
            const SizedBox(height: 16),
            Text(paid ? 'Pesanan Lunas' : 'Pesanan Disimpan',
                style: AppTextStyles.titleLarge),
            const SizedBox(height: 6),
            if (paid) ...[
              Text('Nomor antrian', style: AppTextStyles.caption),
              const SizedBox(height: 2),
              Text(r.queueNumber.isNotEmpty ? r.queueNumber : '—',
                  style: AppTextStyles.displayMedium
                      .copyWith(color: AppColors.espresso)),
            ] else
              Text('Menunggu pembayaran.\nTandai "Lunas (Tunai)" saat dibayar.',
                  textAlign: TextAlign.center,
                  style: AppTextStyles.bodyMedium
                      .copyWith(color: AppColors.textSecondary)),
            const SizedBox(height: 6),
            Text('Total ${Formatters.rupiah(r.total)}',
                style: AppTextStyles.bodyMedium
                    .copyWith(color: AppColors.textSecondary)),
          ],
        ),
        actions: [
          SizedBox(
            width: double.infinity,
            child: NeuButton(
              expand: true,
              accent: true,
              onPressed: () => Navigator.of(dialogCtx).pop(),
              child: Text('Selesai',
                  style: AppTextStyles.button.copyWith(color: Colors.white)),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final total = ref.watch(cartTotalProvider);
    final empty = ref.watch(cartIsEmptyProvider);
    final submitting =
        ref.watch(cashierControllerProvider.select((s) => s.isSubmitting));
    final disabled = submitting || empty;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Tipe pesanan
        Row(
          children: [
            for (final t in OrderType.counterTypes) ...[
              Expanded(
                child: GestureDetector(
                  onTap: () => setState(() => _orderType = t),
                  child: Container(
                    height: 38,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: _orderType == t
                          ? AppColors.espresso
                          : AppColors.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                          color: _orderType == t
                              ? AppColors.espresso
                              : AppColors.border),
                    ),
                    child: Text(t.label,
                        style: AppTextStyles.caption.copyWith(
                          color: _orderType == t
                              ? AppColors.crema
                              : AppColors.textSecondary,
                          fontWeight: FontWeight.w600,
                        )),
                  ),
                ),
              ),
              if (t != OrderType.counterTypes.last) const SizedBox(width: 8),
            ],
          ],
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _nameController,
          textCapitalization: TextCapitalization.words,
          onChanged: (_) {
            if (_nameError != null) setState(() => _nameError = null);
          },
          decoration: InputDecoration(
            hintText: 'Nama pelanggan (wajib)',
            errorText: _nameError,
            isDense: true,
            filled: true,
            fillColor: AppColors.crema,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: AppColors.border),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: AppColors.border),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Text('Total', style: AppTextStyles.bodyMedium),
            const Spacer(),
            Text(Formatters.rupiah(total),
                style: AppTextStyles.titleLarge
                    .copyWith(color: AppColors.amberDark)),
          ],
        ),
        const SizedBox(height: 12),
        if (submitting)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Center(
              child: SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(
                      strokeWidth: 2.6, color: AppColors.amber)),
            ),
          )
        else ...[
          Row(
            children: [
              Expanded(
                child: NeuButton(
                  expand: true,
                  accent: true,
                  onPressed:
                      disabled ? null : () => _submit(CashierPayMode.cash),
                  child: Text('Tunai',
                      style: AppTextStyles.button.copyWith(color: Colors.white)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: NeuButton(
                  expand: true,
                  onPressed:
                      disabled ? null : () => _submit(CashierPayMode.qris),
                  child: Text('QRIS',
                      style: AppTextStyles.button
                          .copyWith(color: AppColors.textPrimary)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          NeuButton(
            expand: true,
            onPressed: disabled ? null : () => _submit(CashierPayMode.balance),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.account_balance_wallet_rounded,
                    size: 18, color: AppColors.espresso),
                const SizedBox(width: 8),
                Text('Bayar pakai Saldo',
                    style: AppTextStyles.button
                        .copyWith(color: AppColors.textPrimary)),
              ],
            ),
          ),
          const SizedBox(height: 8),
          NeuButton(
            expand: true,
            onPressed: disabled ? null : () => _submit(CashierPayMode.save),
            child: Text('Simpan (Bayar Nanti)',
                style:
                    AppTextStyles.button.copyWith(color: AppColors.textPrimary)),
          ),
        ],
      ],
    );
  }
}
