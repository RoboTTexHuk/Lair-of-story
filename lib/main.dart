import 'dart:async';
import 'dart:convert';
import 'dart:io'
    show Platform, HttpHeaders, HttpClient, HttpClientRequest, HttpClientResponse;

import 'package:appsflyer_sdk/appsflyer_sdk.dart' as appsflyer_core;
import 'package:connectivity_plus/connectivity_plus.dart';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show
    MethodChannel,
    SystemChrome,
    SystemUiOverlayStyle,
    MethodCall,
    VoidCallback;
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:http/http.dart' as http;


import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz_zone;

import 'PUGH.dart';
import 'appLAIR.dart';

// ============================================================================
// Константы
// ============================================================================

const String lairDressRetroLoadedOnceKey = 'loaded_once';
const String lairDressRetroStatEndpoint = 'https://ref.lairofstory.life/stat';
const String lairDressRetroCachedFcmKey = 'cached_fcm';
const String lairDressRetroCachedDeepKey = 'cached_deep_push_uri';

const Set<String> lairBankSchemes = {
  'td',
  'rbc',
  'cibc',
  'scotiabank',
  'bmo',
  'bmodigitalbanking',
  'desjardins',
  'tangerine',
  'nationalbank',
  'simplii',
  'dominotoronto',
};

const Set<String> lairBankDomains = {
  'td.com',
  'tdcanadatrust.com',
  'easyweb.td.com',
  'rbc.com',
  'royalbank.com',
  'online.royalbank.com',
  'cibc.com',
  'cibc.ca',
  'online.cibc.com',
  'scotiabank.com',
  'scotiaonline.scotiabank.com',
  'bmo.com',
  'bmo.ca',
  'bmodigitalbanking.com',
  'desjardins.com',
  'tangerine.ca',
  'nbc.ca',
  'nationalbank.ca',
  'simplii.com',
  'simplii.ca',
  'dominotoronto.com',
  'dominobank.com',
};

// ============================================================================
// Лёгкие сервисы
// ============================================================================

class LairLoggerService {
  static final LairLoggerService sharedInstance =
  LairLoggerService._internalConstructor();

  LairLoggerService._internalConstructor();

  factory LairLoggerService() => sharedInstance;

  final Connectivity lairConnectivity = Connectivity();

  void lairLogInfo(Object message) => print('[I] $message');
  void lairLogWarn(Object message) => print('[W] $message');
  void lairLogError(Object message) => print('[E] $message');
}

class LairNetworkService {
  final LairLoggerService lairLogger = LairLoggerService();

  Future<void> lairPostJson(
      String url,
      Map<String, dynamic> data,
      ) async {
    try {
      await http.post(
        Uri.parse(url),
        headers: <String, String>{'Content-Type': 'application/json'},
        body: jsonEncode(data),
      );
    } catch (error) {
      lairLogger.lairLogError('postJson error: $error');
    }
  }
}

// ============================================================================
// Профиль устройства
// ============================================================================

class LairDeviceProfile {
  String? lairDeviceId;
  String? lairSessionId = '';
  String? lairPlatformName;
  String? lairOsVersion;
  String? lairAppVersion;
  String? lairLanguageCode;
  String? lairTimezoneName;
  bool lairPushEnabled = false;

  bool lairSafeAreaEnabled = false;
  String? lairSafeAreaColor;

  String? lairBaseUserAgent;

  Map<String, dynamic>? lairLastPushData;

  Map<String, dynamic>? lairSavels;

  Future<void> lairInitialize() async {
    final DeviceInfoPlugin lairDeviceInfoPlugin = DeviceInfoPlugin();

    if (Platform.isAndroid) {
      final AndroidDeviceInfo lairAndroidInfo =
      await lairDeviceInfoPlugin.androidInfo;
      lairDeviceId = lairAndroidInfo.id;
      lairPlatformName = 'android';
      lairOsVersion = lairAndroidInfo.version.release;
    } else if (Platform.isIOS) {
      final IosDeviceInfo lairIosInfo = await lairDeviceInfoPlugin.iosInfo;
      lairDeviceId = lairIosInfo.identifierForVendor;
      lairPlatformName = 'ios';
      lairOsVersion = lairIosInfo.systemVersion;
    }

    final PackageInfo lairPackageInfo = await PackageInfo.fromPlatform();
    lairAppVersion = lairPackageInfo.version;
    lairLanguageCode = Platform.localeName.split('_').first;
    lairTimezoneName = tz_zone.local.name;
    lairSessionId = 'test-${DateTime.now().millisecondsSinceEpoch}';
  }

  Map<String, dynamic> lairToMap({String? fcmToken}) => <String, dynamic>{
    'fcm_token': fcmToken ?? 'missing_token',
    'device_id': lairDeviceId ?? 'missing_id',
    'app_name': 'lairofstory',
    'instance_id': lairSessionId ?? 'missing_session',
    'platform': lairPlatformName ?? 'missing_system',
    'os_version': lairOsVersion ?? 'missing_build',
    'app_version': lairAppVersion ?? 'missing_app',
    'language': lairLanguageCode ?? 'en',
    'timezone': lairTimezoneName ?? 'UTC',
    'push_enabled': lairPushEnabled,
    'safe_area_native': lairSafeAreaEnabled,
    'useragent': lairBaseUserAgent ?? 'unknown_useragent',
    'savels': lairSavels ?? <String, dynamic>{},
    'fpscashier': 'true',
  };
}

// ============================================================================
// AppsFlyer Spy
// ============================================================================

class LairAnalyticsSpyService {
  appsflyer_core.AppsFlyerOptions? lairAppsFlyerOptions;
  appsflyer_core.AppsflyerSdk? lairAppsFlyerSdk;

  String lairAppsFlyerUid = '';
  String lairAppsFlyerData = '';

  Map<String, dynamic>? lairAppsFlyerOneLinkData;

  void lairStartTracking({VoidCallback? onUpdate}) {
    final appsflyer_core.AppsFlyerOptions lairConfig =
    appsflyer_core.AppsFlyerOptions(
      afDevKey: 'qsBLmy7dAXDQhowM8V3ca4',
      appId: '6761824575',
      showDebug: true,
      timeToWaitForATTUserAuthorization: 0,
    );

    lairAppsFlyerOptions = lairConfig;
    lairAppsFlyerSdk = appsflyer_core.AppsflyerSdk(lairConfig);

    lairAppsFlyerSdk?.initSdk(
      registerConversionDataCallback: true,
      registerOnAppOpenAttributionCallback: true,
      registerOnDeepLinkingCallback: true,
    );

    lairAppsFlyerSdk?.startSDK(
      onSuccess: () =>
          LairLoggerService().lairLogInfo('RetroCarAnalyticsSpy started'),
      onError: (int code, String msg) =>
          LairLoggerService().lairLogError('RetroCarAnalyticsSpy error $code: $msg'),
    );

    lairAppsFlyerSdk?.onInstallConversionData((dynamic value) {
      lairAppsFlyerData = value.toString();
      onUpdate?.call();
    });

    lairAppsFlyerSdk?.getAppsFlyerUID().then((dynamic value) {
      lairAppsFlyerUid = value.toString();
      onUpdate?.call();
    });
  }

  void lairSetOneLinkData(Map<String, dynamic> data) {
    lairAppsFlyerOneLinkData = data;
    LairLoggerService()
        .lairLogInfo('LairAnalyticsSpyService: OneLink data updated: $data');
  }
}

// ============================================================================
// FCM фон
// ============================================================================

@pragma('vm:entry-point')
Future<void> lairFcmBackgroundHandler(RemoteMessage message) async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();

  LairLoggerService().lairLogInfo('bg-fcm: ${message.messageId}');
  LairLoggerService().lairLogInfo('bg-data: ${message.data}');

  final dynamic lairLink = message.data['uri'];
  if (lairLink != null) {
    try {
      final SharedPreferences lairPrefs = await SharedPreferences.getInstance();
      await lairPrefs.setString(
        lairDressRetroCachedDeepKey,
        lairLink.toString(),
      );
    } catch (e) {
      LairLoggerService().lairLogError('bg-fcm save deep failed: $e');
    }
  }
}

// ============================================================================
// FCM Bridge — токен
// ============================================================================

class LairFcmBridge {
  final LairLoggerService lairLogger = LairLoggerService();

  static const MethodChannel _tokenChannel =
  MethodChannel('com.example.fcm/token');

  String? lairToken;
  final List<void Function(String)> lairTokenWaiters =
  <void Function(String)>[];

  String? get lairFcmToken => lairToken;

  Timer? _requestTimer;
  int _requestAttempts = 0;
  final int _maxAttempts = 10;

  LairFcmBridge() {
    _tokenChannel.setMethodCallHandler((MethodCall lairCall) async {
      if (lairCall.method == 'setToken') {
        final String lairTokenString = lairCall.arguments as String;
        lairLogger.lairLogInfo(
            'LairFcmBridge: got token from native channel = $lairTokenString');
        if (lairTokenString.isNotEmpty) {
          lairSetToken(lairTokenString);
        }
      }
    });

    lairRestoreToken();
    _requestNativeToken();
    _startRequestTimer();
  }

  Future<void> _requestNativeToken() async {
    try {
      lairLogger.lairLogInfo('LairFcmBridge: request native getToken()');
      final String? token =
      await _tokenChannel.invokeMethod<String>('getToken');
      if (token != null && token.isNotEmpty) {
        lairLogger.lairLogInfo(
            'LairFcmBridge: native getToken() returns $token');
        lairSetToken(token);
      } else {
        lairLogger.lairLogWarn(
            'LairFcmBridge: native getToken() returned empty');
      }
    } catch (e) {
      lairLogger.lairLogWarn('LairFcmBridge: getToken invoke error: $e');
    }
  }

  void _startRequestTimer() {
    _requestTimer?.cancel();
    _requestAttempts = 0;

    _requestTimer = Timer.periodic(const Duration(seconds: 5), (Timer t) async {
      if ((lairToken ?? '').isNotEmpty) {
        lairLogger.lairLogInfo(
            'LairFcmBridge: token already set, stop request timer');
        t.cancel();
        return;
      }

      if (_requestAttempts >= _maxAttempts) {
        lairLogger.lairLogWarn(
            'LairFcmBridge: max getToken attempts reached, stop timer');
        t.cancel();
        return;
      }

      _requestAttempts++;
      lairLogger.lairLogInfo(
          'LairFcmBridge: retry getToken() attempt #$_requestAttempts');
      await _requestNativeToken();
    });
  }

  Future<void> lairRestoreToken() async {
    try {
      final SharedPreferences lairPrefs = await SharedPreferences.getInstance();
      final String? lairCachedToken =
      lairPrefs.getString(lairDressRetroCachedFcmKey);
      if (lairCachedToken != null && lairCachedToken.isNotEmpty) {
        lairLogger.lairLogInfo(
            'LairFcmBridge: restored cached token = $lairCachedToken');
        lairSetToken(lairCachedToken, notify: false);
      }
    } catch (e) {
      lairLogger.lairLogError('lairRestoreToken error: $e');
    }
  }

  Future<void> lairPersistToken(String newToken) async {
    try {
      final SharedPreferences lairPrefs = await SharedPreferences.getInstance();
      await lairPrefs.setString(lairDressRetroCachedFcmKey, newToken);
    } catch (e) {
      lairLogger.lairLogError('lairPersistToken error: $e');
    }
  }

  void lairSetToken(
      String newToken, {
        bool notify = true,
      }) {
    lairToken = newToken;
    lairPersistToken(newToken);

    if (notify) {
      for (final void Function(String) lairCallback
      in List<void Function(String)>.from(lairTokenWaiters)) {
        try {
          lairCallback(newToken);
        } catch (error) {
          lairLogger.lairLogWarn('fcm waiter error: $error');
        }
      }
      lairTokenWaiters.clear();
    }
  }

  Future<void> lairWaitForToken(
      Function(String token) lairOnToken,
      ) async {
    try {
      await FirebaseMessaging.instance.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );

      if ((lairToken ?? '').isNotEmpty) {
        lairOnToken(lairToken!);
        return;
      }

      lairTokenWaiters.add(lairOnToken);
    } catch (error) {
      lairLogger.lairLogError('lairWaitForToken error: $error');
    }
  }

  void dispose() {
    _requestTimer?.cancel();
  }
}

// ============================================================================
// LAIR Loader Widget (буквы LAIR сверху по буквенно, жёлтые)
// ============================================================================

class LairLetterLoader extends StatefulWidget {
  final Duration totalDuration;
  final Color backgroundColor;

  const LairLetterLoader({
    Key? key,
    required this.totalDuration,
    required this.backgroundColor,
  }) : super(key: key);

  @override
  State<LairLetterLoader> createState() => _LairLetterLoaderState();
}

class _LairLetterLoaderState extends State<LairLetterLoader>
    with SingleTickerProviderStateMixin {
  static const String _lairText = 'LAIR';
  int _lairVisibleLetters = 0;
  Timer? _lairLetterTimer;
  late AnimationController _lairController;
  late Animation<double> _lairSlideAnimation;

  @override
  void initState() {
    super.initState();

    _lairController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );
    _lairSlideAnimation =
        Tween<double>(begin: -1.0, end: 0.0).animate(CurvedAnimation(
          parent: _lairController,
          curve: Curves.easeOutCubic,
        ));

    final int stepMillis =
    (widget.totalDuration.inMilliseconds ~/ _lairText.length);
    _lairLetterTimer = Timer.periodic(
      Duration(milliseconds: stepMillis),
          (Timer t) {
        if (!mounted) return;
        setState(() {
          _lairVisibleLetters++;
          if (_lairVisibleLetters >= _lairText.length) {
            _lairVisibleLetters = _lairText.length;
            t.cancel();
          }
        });
        _lairController.forward(from: 0);
      },
    );
  }

  @override
  void dispose() {
    _lairLetterTimer?.cancel();
    _lairController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      color: widget.backgroundColor,
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          return AnimatedBuilder(
            animation: _lairSlideAnimation,
            builder: (BuildContext context, Widget? child) {
              final double dy =
                  _lairSlideAnimation.value * constraints.maxHeight * 0.3;
              return Transform.translate(
                offset: Offset(0, dy),
                child: Align(
                  alignment: Alignment.topCenter,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 80),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: List<Widget>.generate(_lairText.length,
                              (int index) {
                            final bool visible = index < _lairVisibleLetters;
                            return AnimatedOpacity(
                              duration: const Duration(milliseconds: 200),
                              opacity: visible ? 1.0 : 0.0,
                              child: Text(
                                _lairText[index],
                                style: const TextStyle(
                                  fontSize: 48,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.yellow,
                                  letterSpacing: 4,
                                ),
                              ),
                            );
                          }),
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

// ============================================================================
// Splash / Hall c новым LAIR loader’ом
// ============================================================================

class LairHall extends StatefulWidget {
  const LairHall({Key? key}) : super(key: key);

  @override
  State<LairHall> createState() => _LairHallState();
}

class _LairHallState extends State<LairHall> {
  final LairFcmBridge lairFcmBridgeInstance = LairFcmBridge();
  bool lairNavigatedOnce = false;
  Timer? lairFallbackTimer;

  bool _lairShowLoader = true;

  @override
  void initState() {
    super.initState();

    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Colors.black,
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
    ));

    // FCM токен и переход
    lairFcmBridgeInstance.lairWaitForToken((String lairToken) {
      lairGoToHarbor(lairToken);
    });

    // Фолбек через 8 секунд
    lairFallbackTimer = Timer(
      const Duration(seconds: 8),
          () => lairGoToHarbor(''),
    );

    // Снять loader через 7 секунд
    Timer(const Duration(seconds: 7), () {
      if (!mounted) return;
      setState(() {
        _lairShowLoader = false;
      });
    });
  }

  void lairGoToHarbor(String lairSignal) {
    if (lairNavigatedOnce) return;
    lairNavigatedOnce = true;
    lairFallbackTimer?.cancel();

    Navigator.pushReplacement(
      context,
      MaterialPageRoute<Widget>(
        builder: (BuildContext context) => LairHarbor(lairSignal: lairSignal),
      ),
    );
  }

  @override
  void dispose() {
    lairFallbackTimer?.cancel();
    lairFcmBridgeInstance.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Center(
          child: _lairShowLoader
              ? const LairLetterLoader(
            totalDuration: Duration(seconds: 4),
            backgroundColor: Colors.black,
          )
              : const SizedBox.shrink(),
        ),
      ),
    );
  }
}

// ============================================================================
// ViewModel + Courier
// ============================================================================

class LairBosunViewModel {
  final LairDeviceProfile lairDeviceProfileInstance;
  final LairAnalyticsSpyService lairAnalyticsSpyInstance;

  LairBosunViewModel({
    required this.lairDeviceProfileInstance,
    required this.lairAnalyticsSpyInstance,
  });

  Map<String, dynamic> lairDeviceMap(String? fcmToken) =>
      lairDeviceProfileInstance.lairToMap(fcmToken: fcmToken);

  Map<String, dynamic> lairAppsFlyerPayload(
      String? token, {
        String? deepLink,
      }) {
    final Map<String, dynamic> onelinkData =
        lairAnalyticsSpyInstance.lairAppsFlyerOneLinkData ??
            <String, dynamic>{};

    return <String, dynamic>{
      'content': <String, dynamic>{
        'af_data': lairAnalyticsSpyInstance.lairAppsFlyerData,
        'af_id': lairAnalyticsSpyInstance.lairAppsFlyerUid,
        'fb_app_name': 'lairofstory',
        'app_name': 'lairofstory',
        'onelink': onelinkData,
        'bundle_identifier': 'com.estorylair.ofstirylair.lairofstory',
        'app_version': '1.4.0',
        'apple_id': '6761824575',
        'fcm_token': token ?? 'no_token',
        'device_id': lairDeviceProfileInstance.lairDeviceId ?? 'no_device',
        'instance_id':
        lairDeviceProfileInstance.lairSessionId ?? 'no_instance',
        'platform': lairDeviceProfileInstance.lairPlatformName ?? 'no_type',
        'os_version': lairDeviceProfileInstance.lairOsVersion ?? 'no_os',
        'language': lairDeviceProfileInstance.lairLanguageCode ?? 'en',
        'timezone': lairDeviceProfileInstance.lairTimezoneName ?? 'UTC',
        'push_enabled': lairDeviceProfileInstance.lairPushEnabled,
        'useruid': lairAnalyticsSpyInstance.lairAppsFlyerUid,
        'safearea': lairDeviceProfileInstance.lairSafeAreaEnabled,
        'safearea_color':
        lairDeviceProfileInstance.lairSafeAreaColor ?? '',
        'useragent':
        lairDeviceProfileInstance.lairBaseUserAgent ?? 'unknown_useragent',
        'push':
        lairDeviceProfileInstance.lairLastPushData ?? <String, dynamic>{},
        'deep': deepLink,
      },
    };
  }
}

class LairCourierService {
  final LairBosunViewModel lairBosun;
  final InAppWebViewController? Function() lairGetWebViewController;

  LairCourierService({
    required this.lairBosun,
    required this.lairGetWebViewController,
  });

  Future<InAppWebViewController?> _waitForController({
    Duration timeout = const Duration(seconds: 10),
    Duration interval = const Duration(milliseconds: 200),
  }) async {
    final LairLoggerService logger = LairLoggerService();
    final DateTime start = DateTime.now();

    while (DateTime.now().difference(start) < timeout) {
      final InAppWebViewController? c = lairGetWebViewController();
      if (c != null) {
        return c;
      }
      await Future<void>.delayed(interval);
    }

    logger.lairLogWarn('_waitForController: timeout, controller is still null');
    return null;
  }

  Future<void> lairPutDeviceToLocalStorage(String? token) async {
    final InAppWebViewController? lairController = await _waitForController();
    if (lairController == null) return;

    final Map<String, dynamic> lairMap = lairBosun.lairDeviceMap(token);
    LairLoggerService().lairLogInfo("applocal (${jsonEncode(lairMap)});");

    try {
      await lairController.evaluateJavascript(
        source:
        "localStorage.setItem('app_data', JSON.stringify(${jsonEncode(lairMap)}));",
      );
    } catch (e, st) {
      LairLoggerService()
          .lairLogError('lairPutDeviceToLocalStorage error: $e\n$st');
    }
  }

  Future<void> lairSendRawToPage(
      String? token, {
        String? deepLink,
      }) async {
    final InAppWebViewController? lairController = await _waitForController();
    if (lairController == null) return;

    final Map<String, dynamic> lairPayload =
    lairBosun.lairAppsFlyerPayload(token, deepLink: deepLink);

    final String lairJsonString = jsonEncode(lairPayload);

    LairLoggerService().lairLogInfo('SendRawData: $lairJsonString');

    final String jsSafeJson = jsonEncode(lairJsonString);
    final String jsCode = 'sendRawData($jsSafeJson);';

    try {
      await lairController.evaluateJavascript(source: jsCode);
    } catch (e, st) {
      LairLoggerService()
          .lairLogError('lairSendRawToPage evaluateJavascript error: $e\n$st');
    }
  }
}

// ============================================================================
// Статистика
// ============================================================================

Future<String> lairResolveFinalUrl(
    String startUrl, {
      int maxHops = 10,
    }) async {
  final HttpClient lairHttpClient = HttpClient();

  try {
    Uri lairCurrentUri = Uri.parse(startUrl);

    for (int lairIndex = 0; lairIndex < maxHops; lairIndex++) {
      final HttpClientRequest lairRequest =
      await lairHttpClient.getUrl(lairCurrentUri);
      lairRequest.followRedirects = false;
      final HttpClientResponse lairResponse = await lairRequest.close();

      if (lairResponse.isRedirect) {
        final String? lairLocationHeader =
        lairResponse.headers.value(HttpHeaders.locationHeader);
        if (lairLocationHeader == null || lairLocationHeader.isEmpty) {
          break;
        }

        final Uri lairNextUri = Uri.parse(lairLocationHeader);
        lairCurrentUri = lairNextUri.hasScheme
            ? lairNextUri
            : lairCurrentUri.resolveUri(lairNextUri);
        continue;
      }

      return lairCurrentUri.toString();
    }

    return lairCurrentUri.toString();
  } catch (error) {
    print('goldenLuxuryResolveFinalUrl error: $error');
    return startUrl;
  } finally {
    lairHttpClient.close(force: true);
  }
}

Future<void> lairPostStat({
  required String event,
  required int timeStart,
  required String url,
  required int timeFinish,
  required String appSid,
  int? firstPageLoadTs,
}) async {
  try {
    final String lairResolvedUrl = await lairResolveFinalUrl(url);

    final Map<String, dynamic> lairPayload = <String, dynamic>{
      'event': event,
      'timestart': timeStart,
      'timefinsh': timeFinish,
      'url': lairResolvedUrl,
      'appleID': '6758657360',
      'open_count': '$appSid/$timeStart',
    };

    print('goldenLuxuryStat $lairPayload');

    final http.Response lairResponse = await http.post(
      Uri.parse('$lairDressRetroStatEndpoint/$appSid'),
      headers: <String, String>{
        'Content-Type': 'application/json',
      },
      body: jsonEncode(lairPayload),
    );

    print(
        'goldenLuxuryStat resp=${lairResponse.statusCode} body=${lairResponse.body}');
  } catch (error) {
    print('goldenLuxuryPostStat error: $error');
  }
}

// ============================================================================
// Банковские утилиты
// ============================================================================

bool lairIsBankScheme(Uri uri) {
  final String scheme = uri.scheme.toLowerCase();
  return lairBankSchemes.contains(scheme);
}

bool lairIsBankDomain(Uri uri) {
  final String host = uri.host.toLowerCase();
  if (host.isEmpty) return false;

  for (final String bank in lairBankDomains) {
    final String bankHost = bank.toLowerCase();
    if (host == bankHost || host.endsWith('.$bankHost')) {
      return true;
    }
  }
  return false;
}

Future<bool> lairOpenBank(Uri uri) async {
  try {
    if (lairIsBankScheme(uri)) {
      final bool ok = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      return ok;
    }

    if ((uri.scheme == 'http' || uri.scheme == 'https') &&
        lairIsBankDomain(uri)) {
      final bool ok = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      return ok;
    }
  } catch (e) {
    print('lairOpenBank error: $e; url=$uri');
  }
  return false;
}

// ============================================================================
// Главный WebView — Harbor
// ============================================================================

class LairHarbor extends StatefulWidget {
  final String? lairSignal;

  const LairHarbor({super.key, required this.lairSignal});

  @override
  State<LairHarbor> createState() => _LairHarborState();
}

class _LairHarborState extends State<LairHarbor>
    with WidgetsBindingObserver {
  InAppWebViewController? lairWebViewController;
  final String lairHomeUrl = 'https://ref.lairofstory.life/';

  int lairWebViewKeyCounter = 0;
  DateTime? lairSleepAt;
  bool lairVeilVisible = false;
  double lairWarmProgress = 0.0;
  late Timer lairWarmTimer;
  final int lairWarmSeconds = 6;
  bool lairCoverVisible = true;

  bool lairLoadedOnceSent = false;
  int? lairFirstPageTimestamp;

  LairCourierService? lairCourier;
  LairBosunViewModel? lairBosunInstance;

  String lairCurrentUrl = '';
  int lairStartLoadTimestamp = 0;

  final LairDeviceProfile lairDeviceProfileInstance = LairDeviceProfile();
  final LairAnalyticsSpyService lairAnalyticsSpyInstance =
  LairAnalyticsSpyService();

  final Set<String> lairSpecialSchemes = <String>{
    'tg',
    'telegram',
    'whatsapp',
    'viber',
    'skype',
    'fb-messenger',
    'sgnl',
    'tel',
    'mailto',
    'bnl',
  };

  final Set<String> lairExternalHosts = <String>{
    't.me',
    'telegram.me',
    'telegram.dog',
    'wa.me',
    'api.whatsapp.com',
    'chat.whatsapp.com',
    'm.me',
    'signal.me',
    'bnl.com',
    'www.bnl.com',
    'facebook.com',
    'www.facebook.com',
    'm.facebook.com',
    'instagram.com',
    'www.instagram.com',
    'twitter.com',
    'www.twitter.com',
    'x.com',
    'www.x.com',
  };

  String? lairDeepLinkFromPush;

  String? _baseUserAgent;
  String _currentUserAgent = "";
  String? _currentUrl;

  String? _serverUserAgent;

  bool _safeAreaEnabled = false;
  Color _safeAreaBackgroundColor = const Color(0xFF000000);

  bool _startupSendRawDone = false;

  String? _pendingLoadedJs;

  bool _loadedJsExecutedOnce = false;

  bool _isInGoogleAuth = false;

  List<String> _buttonWhitelist = <String>[];
  bool _showBackButton = false;

  static const MethodChannel _appsFlyerDeepLinkChannel =
  MethodChannel('appsflyer_deeplink_channel');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    lairFirstPageTimestamp = DateTime.now().millisecondsSinceEpoch;
    _currentUrl = lairHomeUrl;

    Future<void>.delayed(const Duration(seconds: 2), () {
      if (mounted) {
        setState(() {
          lairCoverVisible = false;
        });
      }
    });

    Future<void>.delayed(const Duration(seconds: 7), () {
      if (!mounted) return;
      setState(() {
        lairVeilVisible = true;
      });
    });

    _bindPushChannelFromAppDelegate();
    _bindAppsFlyerDeepLinkChannel();
    lairBootHarbor();
  }

  // ======================= AppsFlyer deep link bridge =======================

  void _bindAppsFlyerDeepLinkChannel() {
    _appsFlyerDeepLinkChannel.setMethodCallHandler(
          (MethodCall call) async {
        if (call.method == 'onDeepLink') {
          try {
            final dynamic args = call.arguments;

            Map<String, dynamic> payload;

            print(" Data Deepl link ${args.toString()}");
            if (args is Map) {
              payload = Map<String, dynamic>.from(args as Map);
            } else if (args is String) {
              payload = jsonDecode(args) as Map<String, dynamic>;
            } else {
              payload = <String, dynamic>{'raw': args.toString()};
            }

            LairLoggerService().lairLogInfo(
              'AppsFlyer onDeepLink from iOS: $payload',
            );

            final dynamic raw = payload['raw'];
            if (raw is Map) {
              final Map<String, dynamic> normalized =
              Map<String, dynamic>.from(raw as Map);

              print("One Link Data $normalized");
              lairAnalyticsSpyInstance.lairSetOneLinkData(normalized);
            } else {
              lairAnalyticsSpyInstance.lairSetOneLinkData(payload);
            }
          } catch (e, st) {
            LairLoggerService()
                .lairLogError('Error in onDeepLink handler: $e\n$st');
          }
        }
      },
    );
  }

  // ======================= Push Data bridge из AppDelegate ==================

  void _bindPushChannelFromAppDelegate() {
    const MethodChannel pushChannel = MethodChannel('com.example.fcm/push');

    pushChannel.setMethodCallHandler((MethodCall call) async {
      if (call.method == 'setPushData') {
        try {
          Map<String, dynamic> pushData;
          if (call.arguments is Map) {
            pushData = Map<String, dynamic>.from(call.arguments);
            print("Get Push Data $pushData");
          } else if (call.arguments is String) {
            pushData =
            jsonDecode(call.arguments as String) as Map<String, dynamic>;
          } else {
            pushData = <String, dynamic>{'raw': call.arguments.toString()};
          }

          LairLoggerService()
              .lairLogInfo('Got push data from AppDelegate: $pushData');

          lairDeviceProfileInstance.lairLastPushData = pushData;

          final dynamic uriRaw = pushData['uri'] ?? pushData['deep_link'];
          if (uriRaw != null && uriRaw.toString().isNotEmpty) {
            final String u = uriRaw.toString();
            lairDeepLinkFromPush = u;
            await lairSaveCachedDeep(u);
          }
        } catch (e, st) {
          LairLoggerService()
              .lairLogError('setPushData handler error: $e\n$st');
        }
      }
    });
  }

  // ---------------- User-Agent ----------------

  Future<void> _updateUserAgentFromServerPayload(
      Map<dynamic, dynamic> root) async {
    String? fullua;
    String? uatail;

    final dynamic content = root['content'];
    if (content is Map) {
      if (content['fullua'] != null &&
          content['fullua'].toString().trim().isNotEmpty) {
        fullua = content['fullua'].toString().trim();
      }
      if (content['uatail'] != null &&
          content['uatail'].toString().trim().isNotEmpty) {
        uatail = content['uatail'].toString().trim();
      }
    }

    if (fullua == null &&
        root['fullua'] != null &&
        root['fullua'].toString().trim().isNotEmpty) {
      fullua = root['fullua'].toString().trim();
    }
    if (uatail == null &&
        root['uatail'] != null &&
        root['uatail'].toString().trim().isNotEmpty) {
      uatail = root['uatail'].toString().trim();
    }

    if (uatail == null) {
      final dynamic adata = root['adata'];
      if (adata is Map &&
          adata['uatail'] != null &&
          adata['uatail'].toString().trim().isNotEmpty) {
        uatail = adata['uatail'].toString().trim();
      }
    }

    await _applyUserAgent(fullua: fullua, uatail: uatail);
  }

  Future<void> _applyUserAgent({String? fullua, String? uatail}) async {
    if (lairWebViewController == null) return;

    if (_baseUserAgent == null || _baseUserAgent!.trim().isEmpty) {
      try {
        final ua = await lairWebViewController!.evaluateJavascript(
          source: "navigator.userAgent",
        );
        if (ua is String && ua.trim().isNotEmpty) {
          _baseUserAgent = ua.trim();
          _currentUserAgent = _baseUserAgent!;
          lairDeviceProfileInstance.lairBaseUserAgent = _baseUserAgent;
          LairLoggerService()
              .lairLogInfo('Base User-Agent detected: $_baseUserAgent');
        }
      } catch (e) {
        LairLoggerService()
            .lairLogWarn('Failed to get base userAgent from JS: $e');
      }
    }

    if (_baseUserAgent == null || _baseUserAgent!.trim().isEmpty) {
      LairLoggerService()
          .lairLogWarn('Base User-Agent is still null/empty, skip UA update');
      return;
    }

    LairLoggerService().lairLogInfo(
        'Server UA payload: fullua="$fullua", uatail="$uatail", base="$_baseUserAgent"');

    String newUa;
    if (fullua != null && fullua.trim().isNotEmpty) {
      newUa = fullua.trim();
    } else if (uatail != null && uatail.trim().isNotEmpty) {
      newUa = "${_baseUserAgent!}/${uatail.trim()}";
    } else {
      newUa = "${_baseUserAgent!}";
    }

    _serverUserAgent = newUa;
    LairLoggerService()
        .lairLogInfo('Server UA calculated and stored: $_serverUserAgent');
  }

  Future<void> _applyNormalUserAgentIfNeeded() async {
    if (lairWebViewController == null) return;

    if (_isInGoogleAuth) {
      LairLoggerService().lairLogInfo(
          'Skip normal UA apply because we are in Google auth flow');
      return;
    }

    final String targetUa = _serverUserAgent ?? _baseUserAgent ?? 'random';

    if (targetUa == _currentUserAgent) {
      LairLoggerService()
          .lairLogInfo('Normal UA unchanged, keeping: $_currentUserAgent');
      return;
    }

    LairLoggerService()
        .lairLogInfo('Applying NORMAL WebView User-Agent: $targetUa');

    try {
      await lairWebViewController!.setSettings(
        settings: InAppWebViewSettings(userAgent: targetUa),
      );
      _currentUserAgent = targetUa;
      print('[UA] NORMAL WEBVIEW USER AGENT: $_currentUserAgent');
    } catch (e) {
      LairLoggerService()
          .lairLogError('Error while setting normal User-Agent "$targetUa": $e');
    }
  }

  Future<void> printJsUserAgent() async {
    if (lairWebViewController == null) return;

    try {
      final ua = await lairWebViewController!.evaluateJavascript(
        source: "navigator.userAgent",
      );

      if (ua is String) {
        print('[JS UA] navigator.userAgent = $ua');
      } else {
        print('[JS UA] navigator.userAgent (non-string) = $ua');
      }
    } catch (e, st) {
      print('Error reading navigator.userAgent: $e\n$st');
    }
  }

  Future<void> debugPrintCurrentUserAgent() async {
    LairLoggerService()
        .lairLogInfo('[STATE UA] _currentUserAgent = $_currentUserAgent');
    await printJsUserAgent();
  }

  // ---------- Логика для Google ----------

  bool _isGoogleUrl(Uri uri) {
    final String full = uri.toString().toLowerCase();
    return full.contains('google');
  }

  Future<void> _addRandomToUserAgentForGoogle() async {
    if (lairWebViewController == null) return;

    const String targetUa = 'random';

    if (_currentUserAgent == targetUa && _isInGoogleAuth) {
      LairLoggerService()
          .lairLogInfo('Already in Google flow with random UA, skip reapply');
      return;
    }

    LairLoggerService().lairLogInfo(
        'Switching User-Agent to RANDOM for Google URL: $targetUa');

    try {
      await lairWebViewController!.setSettings(
        settings: InAppWebViewSettings(userAgent: targetUa),
      );
      _currentUserAgent = targetUa;
      _isInGoogleAuth = true;
      print('[UA] GOOGLE RANDOM USER AGENT: $_currentUserAgent');
    } catch (e) {
      LairLoggerService().lairLogError(
          'Error while setting RANDOM User-Agent for Google URL: $e');
    }
  }

  Future<void> _restoreUserAgentAfterGoogleIfNeeded() async {
    if (!_isInGoogleAuth) {
      return;
    }
    LairLoggerService()
        .lairLogInfo('Restoring normal User-Agent after leaving Google URL');
    _isInGoogleAuth = false;
    await _applyNormalUserAgentIfNeeded();
  }

  Future<void> lairLoadLoadedFlag() async {
    final SharedPreferences lairPrefs = await SharedPreferences.getInstance();
    lairLoadedOnceSent = lairPrefs.getBool(lairDressRetroLoadedOnceKey) ?? false;
  }

  Future<void> lairSaveLoadedFlag() async {
    final SharedPreferences lairPrefs = await SharedPreferences.getInstance();
    await lairPrefs.setBool(lairDressRetroLoadedOnceKey, true);
    lairLoadedOnceSent = true;
  }

  Future<void> lairLoadCachedDeep() async {
    try {
      final SharedPreferences lairPrefs = await SharedPreferences.getInstance();
      final String? lairCached = lairPrefs.getString(lairDressRetroCachedDeepKey);
      if ((lairCached ?? '').isNotEmpty) {
        lairDeepLinkFromPush = lairCached;
      }
    } catch (_) {}
  }

  Future<void> lairSaveCachedDeep(String uri) async {
    try {
      final SharedPreferences lairPrefs = await SharedPreferences.getInstance();
      await lairPrefs.setString(lairDressRetroCachedDeepKey, uri);
    } catch (_) {}
  }

  Future<void> lairSendLoadedOnce({
    required String url,
    required int timestart,
  }) async {
    if (lairLoadedOnceSent) return;

    final int lairNow = DateTime.now().millisecondsSinceEpoch;

    await lairPostStat(
      event: 'Loaded',
      timeStart: timestart,
      timeFinish: lairNow,
      url: url,
      appSid: lairAnalyticsSpyInstance.lairAppsFlyerUid,
      firstPageLoadTs: lairFirstPageTimestamp,
    );

    await lairSaveLoadedFlag();
  }

  void lairBootHarbor() {
    lairStartWarmProgress();
    lairWireFcmHandlers();
    lairAnalyticsSpyInstance.lairStartTracking(
      onUpdate: () => setState(() {}),
    );
    lairBindNotificationTap();
    lairPrepareDeviceProfile();
  }

  // ====================== FCM ========================

  void lairWireFcmHandlers() {
    FirebaseMessaging.onMessage.listen((RemoteMessage lairMessage) async {
      final dynamic lairLink = lairMessage.data['uri'];
      if (lairLink != null) {
        final String lairUri = lairLink.toString();
        lairDeepLinkFromPush = lairUri;
        await lairSaveCachedDeep(lairUri);
      } else {
        lairResetHomeAfterDelay();
      }
    });

    FirebaseMessaging.onMessageOpenedApp
        .listen((RemoteMessage lairMessage) async {
      final dynamic lairLink = lairMessage.data['uri'];
      if (lairLink != null) {
        final String lairUri = lairLink.toString();
        lairDeepLinkFromPush = lairUri;
        await lairSaveCachedDeep(lairUri);

        lairNavigateToUri(lairUri);

        await lairPushDeviceInfo();
        await lairPushAppsFlyerData();
      } else {
        lairResetHomeAfterDelay();
      }
    });
  }

  // ====================== Tap по пушу с native ============================

  void lairBindNotificationTap() {
    MethodChannel('com.example.fcm/notification')
        .setMethodCallHandler((MethodCall call) async {
      if (call.method == 'onNotificationTap') {
        final Map<String, dynamic> lairPayload =
        Map<String, dynamic>.from(call.arguments);
        final String? lairUriRaw = lairPayload['uri']?.toString();

        if (lairUriRaw != null &&
            lairUriRaw.isNotEmpty &&
            !lairUriRaw.contains('Нет URI')) {
          final String lairUri = lairUriRaw;
          lairDeepLinkFromPush = lairUri;
          await lairSaveCachedDeep(lairUri);

          if (!context.mounted) return;

          Navigator.pushAndRemoveUntil(
            context,
            MaterialPageRoute<Widget>(
              builder: (BuildContext context) => LairTableView(lairUri),
            ),
                (Route<dynamic> route) => false,
          );

          await lairPushDeviceInfo();
          await lairPushAppsFlyerData();
        }
      }
    });
  }

  Future<void> lairPrepareDeviceProfile() async {
    try {
      await lairDeviceProfileInstance.lairInitialize();

      final FirebaseMessaging lairMessaging = FirebaseMessaging.instance;
      final NotificationSettings lairSettings =
      await lairMessaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );

      lairDeviceProfileInstance.lairPushEnabled =
          lairSettings.authorizationStatus == AuthorizationStatus.authorized ||
              lairSettings.authorizationStatus ==
                  AuthorizationStatus.provisional;

      await lairLoadLoadedFlag();
      await lairLoadCachedDeep();

      lairBosunInstance = LairBosunViewModel(
        lairDeviceProfileInstance: lairDeviceProfileInstance,
        lairAnalyticsSpyInstance: lairAnalyticsSpyInstance,
      );

      lairCourier = LairCourierService(
        lairBosun: lairBosunInstance!,
        lairGetWebViewController: () => lairWebViewController,
      );
    } catch (error) {
      LairLoggerService().lairLogError('prepareDeviceProfile fail: $error');
    }
  }

  void lairNavigateToUri(String link) async {
    try {
      await lairWebViewController?.loadUrl(
        urlRequest: URLRequest(url: WebUri(link)),
      );
    } catch (error) {
      LairLoggerService().lairLogError('navigate error: $error');
    }
  }

  void lairResetHomeAfterDelay() {
    Future<void>.delayed(const Duration(seconds: 3), () {
      try {
        lairWebViewController?.loadUrl(
          urlRequest: URLRequest(url: WebUri(lairHomeUrl)),
        );
      } catch (_) {}
    });
  }

  String? _resolveTokenForShip() {
    if (widget.lairSignal != null && widget.lairSignal!.isNotEmpty) {
      return widget.lairSignal;
    }
    return null;
  }

  Future<void> _sendAllDataToPageTwice() async {
    await lairPushDeviceInfo();

    Future<void>.delayed(const Duration(seconds: 6), () async {
      await lairPushDeviceInfo();
      await lairPushAppsFlyerData();
    });
  }

  Future<void> lairPushDeviceInfo() async {
    final String? lairToken = _resolveTokenForShip();

    try {
      await lairCourier?.lairPutDeviceToLocalStorage(lairToken);
    } catch (error) {
      LairLoggerService().lairLogError('pushDeviceInfo error: $error');
    }
  }

  Future<void> lairPushAppsFlyerData() async {
    final String? lairToken = _resolveTokenForShip();

    try {
      await lairCourier?.lairSendRawToPage(
        lairToken,
        deepLink: lairDeepLinkFromPush,
      );
    } catch (error) {
      LairLoggerService().lairLogError('pushAppsFlyerData error: $error');
    }
  }

  void lairStartWarmProgress() {
    int lairTick = 0;
    lairWarmProgress = 0.0;

    lairWarmTimer =
        Timer.periodic(const Duration(milliseconds: 100), (Timer timer) {
          if (!mounted) return;

          setState(() {
            lairTick++;
            lairWarmProgress = lairTick / (lairWarmSeconds * 10);

            if (lairWarmProgress >= 1.0) {
              lairWarmProgress = 1.0;
              lairWarmTimer.cancel();
            }
          });
        });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      lairSleepAt = DateTime.now();
    }

    if (state == AppLifecycleState.resumed) {
      if (Platform.isIOS && lairSleepAt != null) {
        final DateTime lairNow = DateTime.now();
        final Duration lairDrift = lairNow.difference(lairSleepAt!);

        if (lairDrift > const Duration(minutes: 25)) {
          lairReboardHarbor();
        }
      }
      lairSleepAt = null;
    }
  }

  void lairReboardHarbor() {
    if (!mounted) return;

    WidgetsBinding.instance.addPostFrameCallback((Duration _) {
      if (!mounted) return;

      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute<Widget>(
          builder: (BuildContext context) =>
              LairHarbor(lairSignal: widget.lairSignal),
        ),
            (Route<dynamic> route) => false,
      );
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    lairWarmTimer.cancel();
    super.dispose();
  }

  // ===================== Email / mailto =====================

  bool lairIsBareEmail(Uri uri) {
    final String lairScheme = uri.scheme;
    if (lairScheme.isNotEmpty) return false;
    final String lairRaw = uri.toString();
    return lairRaw.contains('@') && !lairRaw.contains(' ');
  }

  Uri lairToMailto(Uri uri) {
    final String lairFull = uri.toString();
    final List<String> lairParts = lairFull.split('?');
    final String lairEmail = lairParts.first;
    final Map<String, String> lairQueryParams = lairParts.length > 1
        ? Uri.splitQueryString(lairParts[1])
        : <String, String>{};

    return Uri(
      scheme: 'mailto',
      path: lairEmail,
      queryParameters: lairQueryParams.isEmpty ? null : lairQueryParams,
    );
  }

  Future<bool> lairOpenMailExternal(Uri mailto) async {
    try {
      final String scheme = mailto.scheme.toLowerCase();
      final String path = mailto.path.toLowerCase();

      LairLoggerService().lairLogInfo(
          'lairOpenMailExternal: scheme=$scheme path=$path uri=$mailto');

      if (scheme != 'mailto') {
        final bool ok = await launchUrl(
          mailto,
          mode: LaunchMode.externalApplication,
        );
        LairLoggerService()
            .lairLogInfo('lairOpenMailExternal: non-mailto result=$ok');
        return ok;
      }

      final bool can = await canLaunchUrl(mailto);
      LairLoggerService()
          .lairLogInfo('lairOpenMailExternal: canLaunchUrl(mailto) = $can');

      if (can) {
        final bool ok = await launchUrl(
          mailto,
          mode: LaunchMode.externalApplication,
        );
        LairLoggerService()
            .lairLogInfo('lairOpenMailExternal: externalApplication result=$ok');
        if (ok) return true;
      }

      LairLoggerService().lairLogWarn(
          'lairOpenMailExternal: no native handler for mailto, fallback to Gmail Web');
      final Uri gmailUri = lairGmailizeMailto(mailto);
      final bool webOk = await lairOpenWeb(gmailUri);
      LairLoggerService()
          .lairLogInfo('lairOpenMailExternal: Gmail Web fallback result=$webOk');
      return webOk;
    } catch (e, st) {
      LairLoggerService()
          .lairLogError('lairOpenMailExternal error: $e\n$st; url=$mailto');
      return false;
    }
  }

  Future<bool> lairOpenMailWeb(Uri mailto) async {
    final Uri lairGmailUri = lairGmailizeMailto(mailto);
    return lairOpenWeb(lairGmailUri);
  }

  Uri lairGmailizeMailto(Uri mailUri) {
    final Map<String, String> lairQueryParams = mailUri.queryParameters;

    final Map<String, String> lairParams = <String, String>{
      'view': 'cm',
      'fs': '1',
      if (mailUri.path.isNotEmpty) 'to': mailUri.path,
      if ((lairQueryParams['subject'] ?? '').isNotEmpty)
        'su': lairQueryParams['subject']!,
      if ((lairQueryParams['body'] ?? '').isNotEmpty)
        'body': lairQueryParams['body']!,
      if ((lairQueryParams['cc'] ?? '').isNotEmpty)
        'cc': lairQueryParams['cc']!,
      if ((lairQueryParams['bcc'] ?? '').isNotEmpty)
        'bcc': lairQueryParams['bcc']!,
    };

    return Uri.https('mail.google.com', '/mail/', lairParams);
  }

  // =========================================================

  bool lairIsPlatformLink(Uri uri) {
    final String lairScheme = uri.scheme.toLowerCase();
    if (lairSpecialSchemes.contains(lairScheme)) {
      return true;
    }

    if (lairScheme == 'http' || lairScheme == 'https') {
      final String lairHost = uri.host.toLowerCase();

      if (lairExternalHosts.contains(lairHost)) {
        return true;
      }

      if (lairHost.endsWith('t.me')) return true;
      if (lairHost.endsWith('wa.me')) return true;
      if (lairHost.endsWith('m.me')) return true;
      if (lairHost.endsWith('signal.me')) return true;
      if (lairHost.endsWith('facebook.com')) return true;
      if (lairHost.endsWith('instagram.com')) return true;
      if (lairHost.endsWith('twitter.com')) return true;
      if (lairHost.endsWith('x.com')) return true;
    }

    return false;
  }

  String lairDigitsOnly(String source) =>
      source.replaceAll(RegExp(r'[^0-9+]'), '');

  Uri lairHttpizePlatformUri(Uri uri) {
    final String lairScheme = uri.scheme.toLowerCase();

    if (lairScheme == 'tg' || lairScheme == 'telegram') {
      final Map<String, String> lairQp = uri.queryParameters;
      final String? lairDomain = lairQp['domain'];

      if (lairDomain != null && lairDomain.isNotEmpty) {
        return Uri.https(
          't.me',
          '/$lairDomain',
          <String, String>{
            if (lairQp['start'] != null) 'start': lairQp['start']!,
          },
        );
      }

      final String lairPath = uri.path.isNotEmpty ? uri.path : '';

      return Uri.https(
        't.me',
        '/$lairPath',
        uri.queryParameters.isEmpty ? null : uri.queryParameters,
      );
    }

    if ((lairScheme == 'http' || lairScheme == 'https') &&
        uri.host.toLowerCase().endsWith('t.me')) {
      return uri;
    }

    if (lairScheme == 'viber') {
      return uri;
    }

    if (lairScheme == 'whatsapp') {
      final Map<String, String> lairQp = uri.queryParameters;
      final String? lairPhone = lairQp['phone'];
      final String? lairText = lairQp['text'];

      if (lairPhone != null && lairPhone.isNotEmpty) {
        return Uri.https(
          'wa.me',
          '/${lairDigitsOnly(lairPhone)}',
          <String, String>{
            if (lairText != null && lairText.isNotEmpty) 'text': lairText,
          },
        );
      }

      return Uri.https(
        'wa.me',
        '/',
        <String, String>{
          if (lairText != null && lairText.isNotEmpty) 'text': lairText,
        },
      );
    }

    if ((lairScheme == 'http' || lairScheme == 'https') &&
        (uri.host.toLowerCase().endsWith('wa.me') ||
            uri.host.toLowerCase().endsWith('whatsapp.com'))) {
      return uri;
    }

    if (lairScheme == 'skype') {
      return uri;
    }

    if (lairScheme == 'fb-messenger') {
      final String lairPath =
      uri.pathSegments.isNotEmpty ? uri.pathSegments.join('/') : '';
      final Map<String, String> lairQp = uri.queryParameters;

      final String lairId = lairQp['id'] ?? lairQp['user'] ?? lairPath;

      if (lairId.isNotEmpty) {
        return Uri.https(
          'm.me',
          '/$lairId',
          uri.queryParameters.isEmpty ? null : uri.queryParameters,
        );
      }

      return Uri.https(
        'm.me',
        '/',
        uri.queryParameters.isEmpty ? null : uri.queryParameters,
      );
    }

    if (lairScheme == 'sgnl') {
      final Map<String, String> lairQp = uri.queryParameters;
      final String? lairPhone = lairQp['phone'];
      final String? lairUsername = lairQp['username'];

      if (lairPhone != null && lairPhone.isNotEmpty) {
        return Uri.https(
          'signal.me',
          '/#p/${lairDigitsOnly(lairPhone)}',
        );
      }

      if (lairUsername != null && lairUsername.isNotEmpty) {
        return Uri.https(
          'signal.me',
          '/#u/$lairUsername',
        );
      }

      final String lairPath = uri.pathSegments.join('/');
      if (lairPath.isNotEmpty) {
        return Uri.https(
          'signal.me',
          '/$lairPath',
          uri.queryParameters.isEmpty ? null : uri.queryParameters,
        );
      }

      return uri;
    }

    if (lairScheme == 'tel') {
      return Uri.parse('tel:${lairDigitsOnly(uri.path)}');
    }

    if (lairScheme == 'mailto') {
      return uri;
    }

    if (lairScheme == 'bnl') {
      final String lairNewPath = uri.path.isNotEmpty ? uri.path : '';
      return Uri.https(
        'bnl.com',
        '/$lairNewPath',
        uri.queryParameters.isEmpty ? null : uri.queryParameters,
      );
    }

    return uri;
  }

  Future<bool> lairOpenWeb(Uri uri) async {
    try {
      if (await launchUrl(
        uri,
        mode: LaunchMode.inAppBrowserView,
      )) {
        return true;
      }

      return await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
    } catch (error) {
      try {
        return await launchUrl(
          uri,
          mode: LaunchMode.externalApplication,
        );
      } catch (_) {
        return false;
      }
    }
  }

  Future<bool> lairOpenExternal(Uri uri) async {
    try {
      return await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
    } catch (error) {
      return false;
    }
  }

  void lairHandleServerSavedata(String savedata) {
    print('onServerResponse savedata: $savedata');

    if(savedata=='false'){
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute<Widget>(
          builder: (BuildContext context) =>   LairHelpLite(),
        ),
            (Route<dynamic> route) => false,
      );


    }
  }

  Color _parseHexColor(String hex) {
    String value = hex.trim();
    if (value.startsWith('#')) value = value.substring(1);
    if (value.length == 6) {
      value = 'FF$value';
    }
    final intColor = int.tryParse(value, radix: 16) ?? 0xFF000000;
    return Color(intColor);
  }

  Future<void> _updateAppDataInLocalStorageFromProfile() async {
    if (lairWebViewController == null) return;

    final String? token = _resolveTokenForShip();
    final Map<String, dynamic> map =
    lairDeviceProfileInstance.lairToMap(fcmToken: token);

    LairLoggerService()
        .lairLogInfo('updateAppDataFromProfile: ${jsonEncode(map)}');

    try {
      await lairWebViewController!.evaluateJavascript(
        source:
        "localStorage.setItem('app_data', JSON.stringify(${jsonEncode(map)}));",
      );
    } catch (e, st) {
      LairLoggerService().lairLogError(
          'updateAppDataInLocalStorageFromProfile error: $e\n$st');
    }
  }

  void _updateExtraDataFromServerPayload(Map<dynamic, dynamic> root) {
    try {
      final dynamic adataRaw = root['adata'];
      if (adataRaw is Map) {
        final Map adata = adataRaw;

        final dynamic buttonswlRaw = adata['buttonswl'];
        if (buttonswlRaw is List) {
          final List<String> list = buttonswlRaw
              .where((e) => e != null)
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toList();
          setState(() {
            _buttonWhitelist = list;
          });
          LairLoggerService()
              .lairLogInfo('buttonswl updated: $_buttonWhitelist');
          _updateBackButtonVisibility();
        }

        final dynamic savelsRaw = adata['savels'];
        if (savelsRaw is Map) {
          lairDeviceProfileInstance.lairSavels =
          Map<String, dynamic>.from(savelsRaw);
          LairLoggerService().lairLogInfo(
              'savels stored in profile: ${lairDeviceProfileInstance.lairSavels}');
          _updateAppDataInLocalStorageFromProfile();
        }
      }
    } catch (e, st) {
      LairLoggerService()
          .lairLogError('Error in _updateExtraDataFromServerPayload: $e\n$st');
    }
  }

  void _updateSafeAreaFromServerPayload(Map<dynamic, dynamic> root) {
    LairLoggerService()
        .lairLogInfo('SAFEAREA RAW PAYLOAD: ${jsonEncode(root)}');

    bool? safearea;
    String? bgLightHex;
    String? bgDarkHex;

    final dynamic content = root['content'];
    if (content is Map) {
      if (content['safearea'] != null) {
        final dynamic raw = content['safearea'];
        if (raw is bool) {
          safearea = raw;
        } else if (raw is String) {
          final String v = raw.toLowerCase().trim();
          if (v == 'true' || v == '1' || v == 'yes') safearea = true;
          if (v == 'false' || v == '0' || v == 'no') safearea = false;
        } else if (raw is num) {
          safearea = raw != 0;
        }
      }

      if (content['safearea_color'] != null &&
          content['safearea_color'].toString().trim().isNotEmpty) {
        bgLightHex = content['safearea_color'].toString().trim();
        bgDarkHex = bgLightHex;
      }
    }

    final dynamic adata = root['adata'];
    if (adata is Map) {
      if (safearea == null && adata['safearea'] != null) {
        final dynamic raw = adata['safearea'];
        if (raw is bool) {
          safearea = raw;
        } else if (raw is String) {
          final String v = raw.toLowerCase().trim();
          if (v == 'true' || v == '1' || v == 'yes') safearea = true;
          if (v == 'false' || v == '0' || v == 'no') safearea = false;
        } else if (raw is num) {
          safearea = raw != 0;
        }
      }

      if (adata['bgsareaw'] != null &&
          adata['bgsareaw'].toString().trim().isNotEmpty) {
        bgLightHex = adata['bgsareaw'].toString().trim();
      }
      if (adata['bgsareab'] != null &&
          adata['bgsareab'].toString().trim().isNotEmpty) {
        bgDarkHex = adata['bgsareab'].toString().trim();
      }
    }

    if (safearea == null && root['safearea'] != null) {
      final dynamic raw = root['safearea'];
      if (raw is bool) {
        safearea = raw;
      } else if (raw is String) {
        final String v = raw.toLowerCase().trim();
        if (v == 'true' || v == '1' || v == 'yes') safearea = true;
        if (v == 'false' || v == '0' || v == 'no') safearea = false;
      } else if (raw is num) {
        safearea = raw != 0;
      }
    }

    LairLoggerService().lairLogInfo(
        'SAFEAREA PARSED: enabled=$safearea, light=$bgLightHex, dark=$bgDarkHex');

    if (safearea == null) {
      return;
    }

    final Brightness platformBrightness =
        WidgetsBinding.instance.platformDispatcher.platformBrightness;

    String? chosenHex;
    if (platformBrightness == Brightness.light) {
      chosenHex = bgLightHex ?? bgDarkHex;
    } else {
      chosenHex = bgDarkHex ?? bgLightHex;
    }

    final bool enabled = safearea;
    Color background =
    enabled ? const Color(0xFF1A1A22) : const Color(0xFF000000);

    if (enabled && chosenHex != null && chosenHex.isNotEmpty) {
      background = _parseHexColor(chosenHex);
    }

    setState(() {
      _safeAreaEnabled = enabled;
      _safeAreaBackgroundColor = background;
      lairDeviceProfileInstance.lairSafeAreaEnabled = enabled;
      lairDeviceProfileInstance.lairSafeAreaColor =
      enabled ? (chosenHex ?? '#1A1A22') : '';
    });

    LairLoggerService().lairLogInfo(
        'SAFEAREA STATE UPDATED: enabled=$_safeAreaEnabled, color=$_safeAreaBackgroundColor (brightness=$platformBrightness)');
  }

  bool _matchesButtonWhitelist(String url) {
    if (url.isEmpty) return false;
    Uri? uri;
    try {
      uri = Uri.parse(url);
    } catch (_) {
      return false;
    }

    final String host = uri.host.toLowerCase();
    final String full = uri.toString();

    for (final String item in _buttonWhitelist) {
      final String trimmed = item.trim();
      if (trimmed.isEmpty) continue;

      if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
        if (full.startsWith(trimmed)) return true;
      } else {
        final String domain = trimmed.toLowerCase();
        if (host == domain || host.endsWith('.$domain')) return true;
      }
    }

    return false;
  }

  Future<void> _updateBackButtonVisibility() async {
    final String current = _currentUrl ?? lairCurrentUrl;
    final bool shouldShow = _matchesButtonWhitelist(current);
    if (shouldShow != _showBackButton) {
      setState(() {
        _showBackButton = shouldShow;
      });
    }
  }

  Future<void> _handleBackButtonPressed() async {
    if (lairWebViewController == null) return;
    try {
      if (await lairWebViewController!.canGoBack()) {
        await lairWebViewController!.goBack();
      } else {
        await lairWebViewController!.loadUrl(
          urlRequest: URLRequest(url: WebUri(lairHomeUrl)),
        );
      }
    } catch (e, st) {
      LairLoggerService()
          .lairLogError('Error on back button pressed: $e\n$st');
    }
  }



  @override
  Widget build(BuildContext context) {
    lairBindNotificationTap();

    final Color bgColor =
    _safeAreaEnabled ? _safeAreaBackgroundColor : Colors.black;

    final Widget warmLoader = LairLetterLoader(
      totalDuration: const Duration(seconds: 4),
      backgroundColor: bgColor,
    );

    final Widget webView = Stack(
      children: <Widget>[
        if (lairCoverVisible)
          warmLoader
        else
          Container(
            color: bgColor,
            child: Stack(
              children: <Widget>[
                InAppWebView(
                  key: ValueKey<int>(lairWebViewKeyCounter),
                  initialSettings: InAppWebViewSettings(
                    javaScriptEnabled: true,
                    disableDefaultErrorPage: true,
                    mediaPlaybackRequiresUserGesture: false,
                    allowsInlineMediaPlayback: true,
                    allowsPictureInPictureMediaPlayback: true,
                    useOnDownloadStart: true,
                    javaScriptCanOpenWindowsAutomatically: true,
                    useShouldOverrideUrlLoading: true,
                    supportMultipleWindows: true,

                    transparentBackground: true,
                  ),
                  initialUrlRequest: URLRequest(
                    url: WebUri(lairHomeUrl),
                  ),
                  onWebViewCreated:
                      (InAppWebViewController controller) async {
                    lairWebViewController = controller;
                    _currentUrl = lairHomeUrl;

                    lairBosunInstance ??= LairBosunViewModel(
                      lairDeviceProfileInstance: lairDeviceProfileInstance,
                      lairAnalyticsSpyInstance: lairAnalyticsSpyInstance,
                    );

                    lairCourier ??= LairCourierService(
                      lairBosun: lairBosunInstance!,
                      lairGetWebViewController: () => lairWebViewController,
                    );

                    try {
                      final ua = await controller.evaluateJavascript(
                        source: "navigator.userAgent",
                      );
                      if (ua is String && ua.trim().isNotEmpty) {
                        _baseUserAgent = ua.trim();
                        _currentUserAgent = _baseUserAgent!;
                        lairDeviceProfileInstance.lairBaseUserAgent =
                            _baseUserAgent;
                        LairLoggerService().lairLogInfo(
                            'Initial WebView User-Agent: $_baseUserAgent');
                        print(
                            '[UA] INITIAL WEBVIEW USER AGENT: $_baseUserAgent');
                      }
                    } catch (e) {
                      LairLoggerService().lairLogWarn(
                          'Failed to read navigator.userAgent on create: $e');
                    }

                    await _applyNormalUserAgentIfNeeded();

                    controller.addJavaScriptHandler(
                      handlerName: 'onServerResponse',
                      callback: (List<dynamic> args) async {
                        if (args.isEmpty) return null;

                        print("Get Data server $args");

                        try {
                          dynamic first = args[0];

                          if (first is List && first.isNotEmpty) {
                            first = first.first;
                          }

                          if (first is Map) {
                            final Map<dynamic, dynamic> root = first;

                            if (root['savedata'] != null) {
                              lairHandleServerSavedata(
                                  root['savedata'].toString());
                            }

                            _updateExtraDataFromServerPayload(root);
                            _updateSafeAreaFromServerPayload(root);
                            await _updateUserAgentFromServerPayload(root);

                            await _applyNormalUserAgentIfNeeded();

                            try {
                              if (!_loadedJsExecutedOnce) {
                                final dynamic adataRaw = root['adata'];
                                if (adataRaw is Map) {
                                  final Map adata = adataRaw;
                                  final dynamic loadedJsRaw =
                                  adata['loadedjs'];
                                  if (loadedJsRaw != null) {
                                    final String loadedJs =
                                    loadedJsRaw.toString().trim();
                                    if (loadedJs.isNotEmpty) {
                                      _pendingLoadedJs = loadedJs;
                                      LairLoggerService().lairLogInfo(
                                        'loadedjs received, will execute ONCE after 6 seconds',
                                      );

                                      Future<void>.delayed(
                                        const Duration(seconds: 6),
                                            () async {
                                          if (!mounted) return;
                                          if (_loadedJsExecutedOnce) {
                                            LairLoggerService().lairLogInfo(
                                                'Skipping loadedjs: already executed once');
                                            return;
                                          }
                                          if (lairWebViewController == null) {
                                            LairLoggerService().lairLogWarn(
                                                'Skipping loadedjs execution: controller is null');
                                            return;
                                          }
                                          final String? jsToRun =
                                              _pendingLoadedJs;
                                          if (jsToRun == null ||
                                              jsToRun.isEmpty) {
                                            return;
                                          }
                                          LairLoggerService().lairLogInfo(
                                              'Executing loadedjs from server payload (ONCE, delayed 6s)');
                                          try {
                                            await lairWebViewController
                                                ?.evaluateJavascript(
                                              source: jsToRun,
                                            );
                                            _loadedJsExecutedOnce = true;
                                          } catch (e, st) {
                                            LairLoggerService().lairLogError(
                                                'Error executing delayed loadedjs: $e\n$st');
                                          }
                                        },
                                      );
                                    }
                                  }
                                }
                              } else {
                                LairLoggerService().lairLogInfo(
                                    'loadedjs ignored: already executed once earlier');
                              }
                            } catch (e, st) {
                              LairLoggerService().lairLogError(
                                  'Error scheduling loadedjs: $e\n$st');
                            }
                          }
                        } catch (e, st) {
                          print('onServerResponse error: $e\n$st');
                        }

                        return null;
                      },
                    );
                  },
                  onPermissionRequest: (controller, request) async {
                    return PermissionResponse(
                      resources: request.resources,
                      action: PermissionResponseAction.GRANT,
                    );
                  },
                  onLoadStart:
                      (InAppWebViewController controller, Uri? uri) async {
                    setState(() {
                      lairStartLoadTimestamp =
                          DateTime.now().millisecondsSinceEpoch;
                    });

                    final Uri? lairViewUri = uri;
                    if (lairViewUri != null) {
                      _currentUrl = lairViewUri.toString();

                      if (_isGoogleUrl(lairViewUri)) {
                        await _addRandomToUserAgentForGoogle();
                      } else {
                        await _restoreUserAgentAfterGoogleIfNeeded();
                        await _applyNormalUserAgentIfNeeded();
                      }

                      await _updateBackButtonVisibility();

                      if (lairIsBareEmail(lairViewUri)) {
                        try {
                          await controller.stopLoading();
                        } catch (_) {}
                        final Uri lairMailto = lairToMailto(lairViewUri);
                        await lairOpenMailExternal(lairMailto);
                        return;
                      }

                      final String lairScheme =
                      lairViewUri.scheme.toLowerCase();

                      if (lairScheme == 'mailto') {
                        try {
                          await controller.stopLoading();
                        } catch (_) {}
                        await lairOpenMailExternal(lairViewUri);
                        return;
                      }

                      if (lairIsBankScheme(lairViewUri)) {
                        try {
                          await controller.stopLoading();
                        } catch (_) {}
                        await lairOpenBank(lairViewUri);
                        return;
                      }

                      if (lairScheme != 'http' && lairScheme != 'https') {
                        try {
                          await controller.stopLoading();
                        } catch (_) {}
                      }
                    }
                  },
                  onLoadError: (
                      InAppWebViewController controller,
                      Uri? uri,
                      int code,
                      String message,
                      ) async {
                    final int lairNow =
                        DateTime.now().millisecondsSinceEpoch;
                    final String lairEvent =
                        'InAppWebViewError(code=$code, message=$message)';

                    await lairPostStat(
                      event: lairEvent,
                      timeStart: lairNow,
                      timeFinish: lairNow,
                      url: uri?.toString() ?? '',
                      appSid: lairAnalyticsSpyInstance.lairAppsFlyerUid,
                      firstPageLoadTs: lairFirstPageTimestamp,
                    );
                  },
                  onReceivedError: (
                      InAppWebViewController controller,
                      WebResourceRequest request,
                      WebResourceError error,
                      ) async {
                    final int lairNow =
                        DateTime.now().millisecondsSinceEpoch;
                    final String lairDescription =
                    (error.description ?? '').toString();
                    final String lairEvent =
                        'WebResourceError(code=$error, message=$lairDescription)';

                    await lairPostStat(
                      event: lairEvent,
                      timeStart: lairNow,
                      timeFinish: lairNow,
                      url: request.url?.toString() ?? '',
                      appSid: lairAnalyticsSpyInstance.lairAppsFlyerUid,
                      firstPageLoadTs: lairFirstPageTimestamp,
                    );
                  },
                  onLoadStop:
                      (InAppWebViewController controller, Uri? uri) async {
                    setState(() {
                      lairCurrentUrl = uri.toString();
                      _currentUrl = lairCurrentUrl;
                    });
                //    await controller.evaluateJavascript(source: _lairHideOneTrustJs);
                    if (uri != null && !_isGoogleUrl(uri)) {
                      await _restoreUserAgentAfterGoogleIfNeeded();
                      await _applyNormalUserAgentIfNeeded();
                    }

                    await debugPrintCurrentUserAgent();

                    await _sendAllDataToPageTwice();
                    await _updateBackButtonVisibility();

                    Future<void>.delayed(
                      const Duration(seconds: 20),
                          () {
                        lairSendLoadedOnce(
                          url: lairCurrentUrl.toString(),
                          timestart: lairStartLoadTimestamp,
                        );
                      },
                    );
                  },
                  shouldOverrideUrlLoading:
                      (InAppWebViewController controller,
                      NavigationAction action) async {
                    final Uri? lairUri = action.request.url;
                    if (lairUri == null) {
                      return NavigationActionPolicy.ALLOW;
                    }

                    _currentUrl = lairUri.toString();
                    await _updateBackButtonVisibility();

                    if (_isGoogleUrl(lairUri)) {
                      await _addRandomToUserAgentForGoogle();
                    } else {
                      await _restoreUserAgentAfterGoogleIfNeeded();
                      await _applyNormalUserAgentIfNeeded();
                    }

                    if (lairIsBareEmail(lairUri)) {
                      final Uri lairMailto = lairToMailto(lairUri);
                      await lairOpenMailExternal(lairMailto);
                      return NavigationActionPolicy.CANCEL;
                    }

                    final String lairScheme = lairUri.scheme.toLowerCase();

                    if (lairScheme == 'mailto') {
                      await lairOpenMailExternal(lairUri);
                      return NavigationActionPolicy.CANCEL;
                    }

                    if (lairIsBankScheme(lairUri)) {
                      await lairOpenBank(lairUri);
                      return NavigationActionPolicy.CANCEL;
                    }

                    if ((lairScheme == 'http' || lairScheme == 'https') &&
                        lairIsBankDomain(lairUri)) {
                      await lairOpenBank(lairUri);

                      if (_isAdobeRedirect(lairUri)) {
                        if (context.mounted) {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) =>
                                  LairAdobeRedirectScreen(uri: lairUri),
                            ),
                          );
                        }
                        return NavigationActionPolicy.CANCEL;
                      }
                      return NavigationActionPolicy.CANCEL;
                    }

                    if (lairScheme == 'tel') {
                      await launchUrl(
                        lairUri,
                        mode: LaunchMode.externalApplication,
                      );
                      return NavigationActionPolicy.CANCEL;
                    }

                    final String host = lairUri.host.toLowerCase();
                    final bool lairIsSocial =
                        host.endsWith('facebook.com') ||
                            host.endsWith('instagram.com') ||
                            host.endsWith('twitter.com') ||
                            host.endsWith('x.com');

                    if (lairIsSocial) {
                      await lairOpenExternal(lairUri);
                      return NavigationActionPolicy.CANCEL;
                    }

                    if (lairIsPlatformLink(lairUri)) {
                      final Uri lairWebUri =
                      lairHttpizePlatformUri(lairUri);
                      await lairOpenExternal(lairWebUri);
                      return NavigationActionPolicy.CANCEL;
                    }

                    if (lairScheme != 'http' && lairScheme != 'https') {
                      return NavigationActionPolicy.CANCEL;
                    }

                    return NavigationActionPolicy.ALLOW;
                  },
                  onCreateWindow:
                      (InAppWebViewController controller,
                      CreateWindowAction request) async {
                    final Uri? lairUri = request.request.url;
                    if (lairUri == null) {
                      return false;
                    }

                    _currentUrl = lairUri.toString();
                    await _updateBackButtonVisibility();

                    if (_isGoogleUrl(lairUri)) {
                      await _addRandomToUserAgentForGoogle();
                    } else {
                      await _restoreUserAgentAfterGoogleIfNeeded();
                      await _applyNormalUserAgentIfNeeded();
                    }

                    if (lairIsBankScheme(lairUri) ||
                        ((lairUri.scheme == 'http' ||
                            lairUri.scheme == 'https') &&
                            lairIsBankDomain(lairUri))) {
                      await lairOpenBank(lairUri);
                      return false;
                    }

                    if (lairIsBareEmail(lairUri)) {
                      final Uri lairMailto = lairToMailto(lairUri);
                      await lairOpenMailExternal(lairMailto);
                      return false;
                    }

                    final String lairScheme = lairUri.scheme.toLowerCase();

                    if (lairScheme == 'mailto') {
                      await lairOpenMailExternal(lairUri);
                      return false;
                    }

                    if (lairScheme == 'tel') {
                      await launchUrl(
                        lairUri,
                        mode: LaunchMode.externalApplication,
                      );
                      return false;
                    }

                    final String host = lairUri.host.toLowerCase();
                    final bool lairIsSocial =
                        host.endsWith('facebook.com') ||
                            host.endsWith('instagram.com') ||
                            host.endsWith('twitter.com') ||
                            host.endsWith('x.com');

                    if (lairIsSocial) {
                      await lairOpenExternal(lairUri);
                      return false;
                    }

                    if (lairIsPlatformLink(lairUri)) {
                      final Uri lairWebUri =
                      lairHttpizePlatformUri(lairUri);
                      await lairOpenExternal(lairWebUri);
                      return false;
                    }

                    if (lairScheme == 'http' || lairScheme == 'https') {
                      controller.loadUrl(
                        urlRequest: URLRequest(
                          url: WebUri(lairUri.toString()),
                        ),
                      );
                    }

                    return false;
                  },
                  onDownloadStartRequest:
                      (InAppWebViewController controller,
                      DownloadStartRequest req) async {
                    await lairOpenExternal(req.url);
                  },
                ),
                Visibility(
                  visible: !lairVeilVisible,
                  child: warmLoader,
                ),
              ],
            ),
          ),
      ],
    );

    final Widget topBackBar = (_safeAreaEnabled && _showBackButton)
        ? Container(
      color: _safeAreaBackgroundColor,
      padding: const EdgeInsets.only(left: 4, right: 4),
      height: 48,
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.arrow_back, color: Colors.white),
            onPressed: _handleBackButtonPressed,
          ),
        ],
      ),
    )
        : const SizedBox.shrink();

    final Widget fullScreen = Column(
      children: [
        topBackBar,
        Expanded(child: webView),
      ],
    );

    final Widget body = _safeAreaEnabled
        ? SafeArea(
      child: fullScreen,
    )
        : fullScreen;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: bgColor,
        body: SizedBox.expand(
          child: ColoredBox(
            color: bgColor,
            child: body,
          ),
        ),
      ),
    );
  }

  bool _isAdobeRedirect(Uri uri) {
    final String host = uri.host.toLowerCase();
    return host == 'c00.adobe.com';
  }
}

// ---------------------- Экран для c00.adobe.com ----------------------

class LairAdobeRedirectScreen extends StatelessWidget {
  final Uri uri;

  const LairAdobeRedirectScreen({super.key, required this.uri});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: Color(0xFF111111),
      body: Padding(
        padding: EdgeInsets.all(20),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                "Go to the App Store and download the app.",
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                ),
              ),
              SizedBox(height: 24),
              SizedBox(height: 40),
            ],
          ),
        ),
      ),
    );
  }
}


// ============================================================================
// main()
// ============================================================================

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp();
  FirebaseMessaging.onBackgroundMessage(lairFcmBackgroundHandler);

  if (Platform.isAndroid) {
    await InAppWebViewController.setWebContentsDebuggingEnabled(true);
  }

  tz_data.initializeTimeZones();

  runApp(
    const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: LairHall(),
    ),
  );
}