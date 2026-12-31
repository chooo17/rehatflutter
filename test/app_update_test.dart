import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rehat_app/core/network/api_exception.dart';
import 'package:rehat_app/core/network/dio_client.dart';
import 'package:rehat_app/core/storage/secure_storage.dart';
import 'package:rehat_app/features/app_update/data/app_update_service.dart';
import 'package:rehat_app/features/app_update/presentation/app_update_prompt.dart';

class _FakeClient extends DioClient {
  _FakeClient(this.data) : super(storage: SecureStorage());
  final Map<String, dynamic>? data;

  @override
  Future<Response<T>> get<T>(String path, {Map<String, dynamic>? query}) async =>
      Response<T>(
        requestOptions: RequestOptions(path: path),
        data: {'success': true, 'data': data} as T,
      );
}

class _FakeService extends AppUpdateService {
  _FakeService({this.update})
      : super(client: _FakeClient(null), downloader: Dio());

  AppRelease? update;
  int checks = 0;
  int downloads = 0;
  bool failDownload = false;
  final installResults = <bool>[];

  @override
  Future<AppUpdateStatus> check() async {
    checks++;
    return (installed: '1.0.0', update: update);
  }

  @override
  Future<String> download(AppRelease release,
      {required void Function(double) onProgress, CancelToken? cancelToken}) async {
    downloads++;
    if (failDownload) throw ApiException('Unduhan tidak lengkap. Coba lagi.');
    onProgress(1);
    return '/cache/rehat.apk';
  }

  @override
  Future<bool> install(String path) async => installResults.removeAt(0);
}

const _release = AppRelease(
  versionCode: 2101,
  versionName: '1.0.101',
  notes: 'Stiker cup lebih rapi',
  size: 30 * 1024 * 1024,
  apkUrl: 'https://storage/apk',
);

Map<String, dynamic> _json(int code) => {
      'version_code': code,
      'version_name': '1.0.101',
      'notes': '',
      'size': 10,
      'apk_url': 'https://storage/apk',
    };

void main() {
  final messenger = TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;

  group('check', () {
    var supported = true;
    setUp(() {
      supported = true;
      messenger.setMockMethodCallHandler(
        AppUpdateService.channel,
        (_) async => {
          'versionCode': 2100,
          'versionName': '1.0.100',
          'supported': supported,
          'apkPath': '/cache/rehat.apk',
        },
      );
    });
    tearDown(() => messenger.setMockMethodCallHandler(AppUpdateService.channel, null));

    Future<AppRelease?> check(Map<String, dynamic>? data) async =>
        (await AppUpdateService(client: _FakeClient(data), downloader: Dio()).check()).update;

    test('hanya menawarkan versi yang lebih baru', () async {
      expect((await check(_json(2101)))?.versionCode, 2101);
      expect(await check(_json(2100)), isNull);
      expect(await check(_json(2099)), isNull);
    });

    test('belum ada rilis di server -> tidak ada tawaran', () async {
      expect(await check(null), isNull);
    });

    test('HP non-arm64 tidak ditawari APK yang tak bisa dipasang', () async {
      supported = false;
      expect(await check(_json(2101)), isNull);
    });
  });

  group('tampilan', () {
    Future<void> pump(WidgetTester tester, _FakeService service, Widget child) =>
        tester.pumpWidget(ProviderScope(
          overrides: [appUpdateServiceProvider.overrideWithValue(service)],
          child: MaterialApp(home: Scaffold(body: child)),
        ));

    testWidgets('izin diminta dulu, lalu Pasang tanpa mengunduh ulang', (tester) async {
      final service = _FakeService(update: _release)..installResults.addAll([false, true]);
      await pump(tester, service, const AppUpdateDialog(release: _release));
      expect(find.text('Versi 1.0.101, 30 MB'), findsOneWidget);
      expect(find.text('Stiker cup lebih rapi'), findsOneWidget);

      await tester.tap(find.text('Perbarui'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Izinkan Rehat memasang'), findsOneWidget);

      await tester.tap(find.text('Pasang'));
      await tester.pumpAndSettle();
      expect(service.downloads, 1);
      expect(find.textContaining('layar Android'), findsOneWidget);
    });

    testWidgets('unduhan gagal: pesan tampil dan bisa dicoba lagi', (tester) async {
      final service = _FakeService(update: _release)
        ..failDownload = true
        ..installResults.add(true);
      await pump(tester, service, const AppUpdateDialog(release: _release));
      await tester.tap(find.text('Perbarui'));
      await tester.pumpAndSettle();
      expect(find.text('Unduhan tidak lengkap. Coba lagi.'), findsOneWidget);

      service.failDownload = false;
      await tester.tap(find.text('Perbarui'));
      await tester.pumpAndSettle();
      expect(find.textContaining('layar Android'), findsOneWidget);
    });

    testWidgets('setelah Nanti: diam saat app dibuka lagi, muncul bila notifikasi diketuk',
        (tester) async {
      final service = _FakeService(update: _release);
      await pump(tester, service, const AppUpdateWatcher());
      await tester.pumpAndSettle();
      expect(find.byType(AppUpdateDialog), findsOneWidget);
      await tester.tap(find.text('Nanti'));
      await tester.pumpAndSettle();

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.byType(AppUpdateDialog), findsNothing);
      expect(service.checks, 1);

      ProviderScope.containerOf(tester.element(find.byType(AppUpdateWatcher)))
          .read(appUpdateTapProvider.notifier)
          .state++;
      await tester.pumpAndSettle();
      expect(find.byType(AppUpdateDialog), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('tidak ada versi baru -> kasir tidak diganggu', (tester) async {
      await pump(tester, _FakeService(), const AppUpdateWatcher());
      await tester.pumpAndSettle();
      expect(find.byType(AppUpdateDialog), findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  });
}
