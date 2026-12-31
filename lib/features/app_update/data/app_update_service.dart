import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/constants/api_constants.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/network/dio_client.dart';

/// Rilis APK kasir yang ditawarkan backend.
class AppRelease {
  const AppRelease({
    required this.versionCode,
    required this.versionName,
    required this.notes,
    required this.size,
    required this.apkUrl,
  });

  final int versionCode;
  final String versionName;
  final String notes;
  final int size;

  /// Tautan unduh sementara (kedaluwarsa ±1 jam).
  final String apkUrl;

  factory AppRelease.fromJson(Map<String, dynamic> j) => AppRelease(
        versionCode: (j['version_code'] as num).toInt(),
        versionName: j['version_name'].toString(),
        notes: (j['notes'] ?? '').toString(),
        size: (j['size'] as num).toInt(),
        apkUrl: j['apk_url'].toString(),
      );
}

/// Hasil pengecekan: versi terpasang + rilis yang LEBIH BARU (bila ada).
typedef AppUpdateStatus = ({String installed, AppRelease? update});

/// Pembaruan aplikasi kasir (Android, build admin) dari dalam aplikasi.
class AppUpdateService {
  AppUpdateService({required DioClient client, required Dio downloader})
      : _client = client,
        _downloader = downloader;

  static const channel = MethodChannel('rehat/app_update');

  final DioClient _client;

  /// Dio polos: tautan unduh milik storage, jadi token login tak boleh ikut.
  final Dio _downloader;

  static bool get isAvailable =>
      AppConfig.isAdminBuild &&
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android;

  Future<Map<String, dynamic>> _info() async =>
      (await channel.invokeMapMethod<String, dynamic>('info'))!;

  Future<AppUpdateStatus> check() async {
    final info = await _info();
    final installed = info['versionName'].toString();
    if (info['supported'] != true) return (installed: installed, update: null);

    final res = await _client.get<dynamic>(ApiConstants.appReleaseLatest);
    final data = res.data is Map ? res.data['data'] : null;
    if (data is! Map) return (installed: installed, update: null);

    final release = AppRelease.fromJson(Map<String, dynamic>.from(data));
    final newer = release.versionCode > (info['versionCode'] as int);
    return (installed: installed, update: newer ? release : null);
  }

  /// Mengunduh APK dan mengembalikan lokasinya. [onProgress] bernilai 0..1.
  Future<String> download(
    AppRelease release, {
    required void Function(double) onProgress,
    CancelToken? cancelToken,
  }) async {
    final path = (await _info())['apkPath'] as String;
    var received = 0;
    try {
      await _downloader.download(
        release.apkUrl,
        path,
        cancelToken: cancelToken,
        onReceiveProgress: (count, _) {
          received = count;
          onProgress((count / release.size).clamp(0.0, 1.0));
        },
      );
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
    if (received != release.size) {
      throw ApiException('Unduhan tidak lengkap. Coba lagi.');
    }
    return path;
  }

  /// `true` = layar pemasangan Android terbuka; `false` = Android membuka
  /// pengaturan izin dulu, pengguna perlu kembali lalu memasang lagi.
  Future<bool> install(String path) async =>
      (await channel.invokeMethod<bool>('install', path)) ?? false;
}

final appUpdateServiceProvider = Provider<AppUpdateService>((ref) {
  return AppUpdateService(
    client: ref.watch(dioClientProvider),
    downloader: Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 30), // jeda antar potongan data
    )),
  );
});

/// Bertambah tiap notifikasi "versi baru" diketuk (lihat `FcmService`).
final appUpdateTapProvider = StateProvider<int>((ref) => 0);
