import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_text_styles.dart';
import '../../../core/network/api_exception.dart';
import '../data/app_update_service.dart';

bool _dialogOpen = false;

Future<void> _showUpdate(BuildContext context, AppRelease release) async {
  if (_dialogOpen) return;
  _dialogOpen = true;
  try {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AppUpdateDialog(release: release),
    );
  } finally {
    _dialogOpen = false;
  }
}

/// Pengecekan manual dari Profil: selalu memberi jawaban ke pengguna.
Future<void> checkAppUpdate(BuildContext context, WidgetRef ref) async {
  final messenger = ScaffoldMessenger.of(context);
  void say(String text) => messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
  try {
    final status = await ref.read(appUpdateServiceProvider).check();
    if (!context.mounted) return;
    final update = status.update;
    if (update == null) {
      say('Aplikasi sudah versi terbaru (${status.installed}).');
    } else {
      await _showUpdate(context, update);
    }
  } on ApiException catch (e) {
    say(e.message);
  } on PlatformException {
    say('Gagal memeriksa pembaruan.');
  }
}

/// Widget tak-terlihat: mengecek versi baru saat aplikasi dibuka, saat kembali
/// ke depan, dan saat notifikasi pembaruan diketuk. Setelah "Nanti", tawaran
/// otomatis ditahan beberapa jam agar tak mengganggu kasir yang sedang ramai.
class AppUpdateWatcher extends ConsumerStatefulWidget {
  const AppUpdateWatcher({super.key});

  static const snooze = Duration(hours: 4);

  @override
  ConsumerState<AppUpdateWatcher> createState() => _AppUpdateWatcherState();
}

class _AppUpdateWatcherState extends ConsumerState<AppUpdateWatcher>
    with WidgetsBindingObserver {
  DateTime? _lastOffer;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _check({bool force = false}) async {
    if (!AppUpdateService.isAvailable || _checking || !mounted) return;
    final last = _lastOffer;
    if (!force &&
        last != null &&
        DateTime.now().difference(last) < AppUpdateWatcher.snooze) {
      return;
    }
    _checking = true;
    try {
      final update = (await ref.read(appUpdateServiceProvider).check()).update;
      if (update == null || !mounted) return;
      await _showUpdate(context, update);
      _lastOffer = DateTime.now();
    } catch (e) {
      // Pengecekan otomatis tak boleh mengganggu kasir; dicoba lagi nanti.
      debugPrint('[app-update] pengecekan dilewati: $e');
    } finally {
      _checking = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(appUpdateTapProvider, (_, __) => _check(force: true));
    return const SizedBox.shrink();
  }
}

/// Tawaran versi baru: unduh → pasang.
class AppUpdateDialog extends ConsumerStatefulWidget {
  const AppUpdateDialog({super.key, required this.release});

  final AppRelease release;

  @override
  ConsumerState<AppUpdateDialog> createState() => _AppUpdateDialogState();
}

class _AppUpdateDialogState extends ConsumerState<AppUpdateDialog> {
  final _cancel = CancelToken();
  double? _progress; // non-null = sedang mengunduh
  String? _apkPath; // non-null = sudah terunduh
  String? _message;
  bool _isError = false;

  @override
  void dispose() {
    _cancel.cancel();
    super.dispose();
  }

  void _say(String text, {bool error = false}) {
    if (!mounted) return;
    setState(() {
      _progress = null;
      _message = text;
      _isError = error;
    });
  }

  Future<void> _run() async {
    final service = ref.read(appUpdateServiceProvider);
    setState(() => _message = null);
    try {
      if (_apkPath == null) {
        setState(() => _progress = 0);
        // Ambil ulang: tautan unduh kedaluwarsa bila dialog lama terbuka.
        final latest = (await service.check()).update ?? widget.release;
        final path = await service.download(
          latest,
          cancelToken: _cancel,
          onProgress: (v) {
            if (mounted) setState(() => _progress = v);
          },
        );
        if (!mounted) return;
        setState(() {
          _progress = null;
          _apkPath = path;
        });
      }
      final opened = await service.install(_apkPath!);
      _say(opened
          ? 'Ketuk Pasang di layar Android. Jika tertutup, ketuk Pasang di sini lagi.'
          : 'Izinkan Rehat memasang aplikasi, lalu kembali ke sini dan ketuk Pasang.');
    } on ApiException catch (e) {
      _say(e.message, error: true);
    } on PlatformException {
      _apkPath = null; // unduh ulang, berkas mungkin sudah dibersihkan Android
      _say('Gagal membuka pemasangan. Coba lagi.', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final release = widget.release;
    final progress = _progress;
    final message = _message;
    return PopScope(
      canPop: progress == null,
      child: AlertDialog(
        title: const Text('Versi baru tersedia'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Versi ${release.versionName}, '
                '${(release.size / (1024 * 1024)).ceil()} MB',
                style: AppTextStyles.bodyMedium
                    .copyWith(color: AppColors.textSecondary),
              ),
              if (release.notes.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(release.notes, style: AppTextStyles.bodyMedium),
              ],
              if (progress != null) ...[
                const SizedBox(height: 20),
                LinearProgressIndicator(
                  value: progress == 0 ? null : progress,
                  color: AppColors.amber,
                ),
                const SizedBox(height: 8),
                Text('Mengunduh ${(progress * 100).floor()}%',
                    style: AppTextStyles.caption),
              ],
              if (message != null) ...[
                const SizedBox(height: 16),
                Text(message,
                    style: AppTextStyles.bodyMedium.copyWith(
                        color: _isError
                            ? AppColors.error
                            : AppColors.textPrimary)),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(progress == null ? 'Nanti' : 'Batal'),
          ),
          FilledButton(
            onPressed: progress == null ? _run : null,
            child: Text(_apkPath == null ? 'Perbarui' : 'Pasang'),
          ),
        ],
      ),
    );
  }
}
