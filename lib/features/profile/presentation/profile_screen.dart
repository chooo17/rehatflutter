import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_text_styles.dart';
import '../../../core/router/route_names.dart';
import '../../../core/utils/responsive.dart';
import '../../../core/theme/theme_controller.dart';
import '../../../shared/widgets/neu.dart';
import '../../app_update/data/app_update_service.dart';
import '../../app_update/presentation/app_update_prompt.dart';
import '../../auth/application/auth_controller.dart';

/// Profil pengguna & pengaturan.
class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Profil')),
      body: LayoutBuilder(builder: (context, c) {
        final identity = Row(
          children: [
            NeuCard(
              padding: EdgeInsets.zero,
              radius: 20,
              child: SizedBox(
                width: 64,
                height: 64,
                child: (user?.avatarUrl != null && user!.avatarUrl!.isNotEmpty)
                    ? CachedNetworkImage(
                        imageUrl: user.avatarUrl!,
                        fit: BoxFit.cover,
                        errorWidget: (_, __, ___) => Icon(Icons.person_rounded,
                            color: AppColors.amberDark, size: 32),
                      )
                    : Icon(Icons.person_rounded,
                        color: AppColors.amberDark, size: 32),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    user?.name.isNotEmpty == true
                        ? user!.name
                        : 'Sahabat Rehat',
                    style: AppTextStyles.titleLarge,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    user?.phone ?? '-',
                    style: AppTextStyles.bodyMedium
                        .copyWith(color: AppColors.textSecondary),
                  ),
                ],
              ),
            ),
          ],
        );
        final account = <Widget>[
          _tile(Icons.person_outline_rounded, 'Edit profil',
              onTap: () => context.pushNamed(RouteNames.editProfile)),
          _tile(Icons.account_balance_wallet_outlined, 'Saldo Saya',
              onTap: () => context.pushNamed(RouteNames.wallet)),
          _tile(Icons.card_giftcard_outlined, 'Ajak Teman',
              onTap: () => context.pushNamed(RouteNames.referral)),
          // Satu pintu "Pesanan": admin → halaman pesanan terpadu (semua pesanan
          // toko); pelanggan → riwayat pesanannya sendiri.
          _tile(Icons.receipt_long_outlined, 'Pesanan',
              onTap: () => context.pushNamed(user?.isAdmin == true
                  ? RouteNames.adminOrders
                  : RouteNames.orderHistory)),
          _tile(Icons.location_on_outlined, 'Alamat saya',
              onTap: () => context.pushNamed(RouteNames.addresses)),
          if (user?.isCourier == true)
            _tile(Icons.delivery_dining_rounded, 'Antaran',
                onTap: () => context.pushNamed(RouteNames.courier)),
          _tile(Icons.local_offer_outlined, 'Voucher saya',
              onTap: () => context.goNamed(RouteNames.loyalty)),
          _tile(Icons.notifications_none_rounded, 'Notifikasi',
              onTap: () => context.pushNamed(RouteNames.notifications)),
          _tile(Icons.help_outline_rounded, 'Bantuan',
              onTap: () => context.pushNamed(RouteNames.help)),
        ];
        final admin = <Widget>[
          if (user?.isAdmin == true) ...[
            _tile(Icons.insights_rounded, 'Dashboard Penjualan',
                onTap: () => context.pushNamed(RouteNames.adminDashboard)),
            _tile(Icons.query_stats_rounded, 'Analitik',
                onTap: () => context.pushNamed(RouteNames.adminAnalytics)),
            _tile(Icons.point_of_sale_rounded, 'Tutup Kasir',
                onTap: () => context.pushNamed(RouteNames.closingReport)),
            _tile(Icons.delivery_dining_outlined, 'Delivery & Kurir',
                onTap: () => context.pushNamed(RouteNames.adminStoreSettings)),
            _tile(Icons.groups_rounded, 'Segmen Pelanggan',
                onTap: () => context.pushNamed(RouteNames.customerSegments)),
            _tile(Icons.restaurant_menu_rounded, 'Kelola Menu',
                onTap: () => context.pushNamed(RouteNames.adminMenuManage)),
            _tile(Icons.qr_code_2_rounded, 'QR Meja',
                onTap: () => context.pushNamed(RouteNames.adminQrTables)),
            _tile(Icons.inventory_2_outlined, 'HPP & Margin Menu',
                onTap: () => context.pushNamed(RouteNames.adminMenuCost)),
            _tile(Icons.admin_panel_settings_outlined, 'Kelola Gambar Menu',
                onTap: () => context.pushNamed(RouteNames.adminMenuImages)),
            _tile(Icons.campaign_outlined, 'Kelola Banner',
                onTap: () => context.pushNamed(RouteNames.adminBanners)),
            _tile(Icons.print_rounded, 'Printer & Struk',
                onTap: () => context.pushNamed(RouteNames.printerSettings)),
            if (AppUpdateService.isAvailable)
              _tile(Icons.system_update_rounded, 'Pembaruan Aplikasi',
                  onTap: () => checkAppUpdate(context, ref)),
          ],
        ];
        final settings = <Widget>[
          Text('Tampilan', style: AppTextStyles.titleMedium),
          const SizedBox(height: 10),
          _ThemeModeSelector(
            mode: ref.watch(themeModeControllerProvider),
            onChanged: (m) =>
                ref.read(themeModeControllerProvider.notifier).setMode(m),
          ),
          const SizedBox(height: 24),
          NeuButton(
            expand: true,
            onPressed: () => _confirmLogout(context, ref),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.logout_rounded,
                    color: AppColors.error, size: 20),
                const SizedBox(width: 8),
                Text('Keluar',
                    style:
                        AppTextStyles.button.copyWith(color: AppColors.error)),
              ],
            ),
          ),
        ];

        // Layar lebar: identitas + pengaturan di kolom kiri, menu sebagai grid
        // berkelompok di kanan — mengisi lebar tanpa baris yang melar.
        if (c.maxWidth >= 900) {
          return ListView(
            padding: const EdgeInsets.fromLTRB(32, 8, 32, 32),
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 320,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        identity,
                        const SizedBox(height: 24),
                        ...settings,
                      ],
                    ),
                  ),
                  const SizedBox(width: 40),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Akun', style: AppTextStyles.titleMedium),
                        const SizedBox(height: 12),
                        ResponsiveGrid(
                            minItemWidth: 260,
                            maxColumns: 3,
                            children: account),
                        if (admin.isNotEmpty) ...[
                          const SizedBox(height: 28),
                          Text('Admin', style: AppTextStyles.titleMedium),
                          const SizedBox(height: 12),
                          ResponsiveGrid(
                              minItemWidth: 260,
                              maxColumns: 3,
                              children: admin),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ],
          );
        }

        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          children: [
            identity,
            const SizedBox(height: 28),
            for (final t in [...account, ...admin])
              Padding(padding: const EdgeInsets.only(bottom: 10), child: t),
            const SizedBox(height: 24),
            ...settings,
          ],
        );
      }),
    );
  }

  /// Baris menu: tiap item adalah kartu neumorphic timbul dengan depth &
  /// efek tekan sendiri.
  Widget _tile(IconData icon, String label, {VoidCallback? onTap}) {
    return NeuCard(
      onTap: onTap ?? () {},
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      radius: 16,
      child: Row(
        children: [
          NeuInset(
            padding: EdgeInsets.zero,
            radius: 11,
            child: SizedBox(
              width: 38,
              height: 38,
              child: Icon(icon, color: AppColors.amberDark, size: 20),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(child: Text(label, style: AppTextStyles.bodyLarge)),
          Icon(Icons.chevron_right_rounded, color: AppColors.textSecondary),
        ],
      ),
    );
  }

  Future<void> _confirmLogout(BuildContext context, WidgetRef ref) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Keluar', style: AppTextStyles.headline),
        content: Text('Yakin ingin keluar dari akun?',
            style: AppTextStyles.bodyMedium),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Keluar',
                style: AppTextStyles.label.copyWith(color: AppColors.error)),
          ),
        ],
      ),
    );
    if (yes == true) {
      await ref.read(authControllerProvider.notifier).logout();
      // Redirect router akan otomatis mengarahkan ke halaman login.
    }
  }
}

/// Pemilih mode tema: Sistem / Terang / Gelap.
class _ThemeModeSelector extends StatelessWidget {
  const _ThemeModeSelector({required this.mode, required this.onChanged});

  final ThemeMode mode;
  final ValueChanged<ThemeMode> onChanged;

  static const _options = [
    (ThemeMode.system, 'Sistem', Icons.brightness_auto_rounded),
    (ThemeMode.light, 'Terang', Icons.light_mode_rounded),
    (ThemeMode.dark, 'Gelap', Icons.dark_mode_rounded),
  ];

  @override
  Widget build(BuildContext context) {
    return NeuInset(
      padding: const EdgeInsets.all(6),
      radius: 16,
      child: Row(
        children: [
          for (final (m, label, icon) in _options)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(2),
                child: NeuButton(
                  onPressed: () => onChanged(m),
                  accent: m == mode,
                  radius: 11,
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Column(
                    children: [
                      Icon(icon,
                          size: 20,
                          color: m == mode
                              ? Colors.white
                              : AppColors.textSecondary),
                      const SizedBox(height: 4),
                      Text(
                        label,
                        style: AppTextStyles.caption.copyWith(
                          color: m == mode
                              ? Colors.white
                              : AppColors.textSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
