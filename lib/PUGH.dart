import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as LairMath;
import 'dart:ui';

import 'package:appsflyer_sdk/appsflyer_sdk.dart'
    show AppsFlyerOptions, AppsflyerSdk;
import 'package:device_info_plus/device_info_plus.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show MethodCall, MethodChannel, SystemUiOverlayStyle, SystemChrome;
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as LairTimezoneData;
import 'package:timezone/timezone.dart' as LairTimezone;
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

// Если эти классы есть в main.dart – оставь импорт.
import 'main.dart' show MafiaHarbor, CaptainHarbor, BillHarbor;

// ============================================================================
// LAIR инфраструктура (бывшая Dress Retro инфраструктура)
// ============================================================================

class LairLogger {
  const LairLogger();

  void lairLogInfo(Object lairMessage) =>
      debugPrint('[DressRetroLogger] $lairMessage');

  void lairLogWarn(Object lairMessage) =>
      debugPrint('[DressRetroLogger/WARN] $lairMessage');

  void lairLogError(Object lairMessage) =>
      debugPrint('[DressRetroLogger/ERR] $lairMessage');
}

class LairVault {
  static final LairVault sharedInstance = LairVault._internalConstructor();
  LairVault._internalConstructor();
  factory LairVault() => sharedInstance;

  final LairLogger lairLoggerInstance = const LairLogger();
}

// ============================================================================
// Константы (статистика/кеш) — строки в кавычках не меняем
// ============================================================================

const String lairMetrLoadedOnceKey = 'wheel_loaded_once';
const String lairMetrStatEndpoint = 'https://getgame.portalroullete.bar/stat';
const String lairMetrCachedFcmKey = 'wheel_cached_fcm';

// ============================================================================
// Утилиты: LairKit (бывший DressRetroKit)
// ============================================================================

class LairKit {
  static bool lairLooksLikeBareMail(Uri lairUri) {
    final String lairScheme = lairUri.scheme;
    if (lairScheme.isNotEmpty) return false;
    final String lairRaw = lairUri.toString();
    return lairRaw.contains('@') && !lairRaw.contains(' ');
  }

  static Uri lairToMailto(Uri lairUri) {
    final String lairFull = lairUri.toString();
    final List<String> lairBits = lairFull.split('?');
    final String lairWho = lairBits.first;
    final Map<String, String> lairQuery =
    lairBits.length > 1 ? Uri.splitQueryString(lairBits[1]) : <String, String>{};
    return Uri(
      scheme: 'mailto',
      path: lairWho,
      queryParameters: lairQuery.isEmpty ? null : lairQuery,
    );
  }

  static Uri lairGmailize(Uri lairMailUri) {
    final Map<String, String> lairQp = lairMailUri.queryParameters;
    final Map<String, String> lairParams = <String, String>{
      'view': 'cm',
      'fs': '1',
      if (lairMailUri.path.isNotEmpty) 'to': lairMailUri.path,
      if ((lairQp['subject'] ?? '').isNotEmpty) 'su': lairQp['subject']!,
      if ((lairQp['body'] ?? '').isNotEmpty) 'body': lairQp['body']!,
      if ((lairQp['cc'] ?? '').isNotEmpty) 'cc': lairQp['cc']!,
      if ((lairQp['bcc'] ?? '').isNotEmpty) 'bcc': lairQp['bcc']!,
    };
    return Uri.https('mail.google.com', '/mail/', lairParams);
  }

  static String lairDigitsOnly(String lairSource) =>
      lairSource.replaceAll(RegExp(r'[^0-9+]'), '');
}

// ============================================================================
// Сервис открытия ссылок: LairLinker (бывший DressRetroLinker)
// ============================================================================

class LairLinker {
  static Future<bool> lairOpen(Uri lairUri) async {
    try {
      if (await launchUrl(
        lairUri,
        mode: LaunchMode.inAppBrowserView,
      )) {
        return true;
      }
      return await launchUrl(
        lairUri,
        mode: LaunchMode.externalApplication,
      );
    } catch (lairError) {
      debugPrint('DressRetroLinker error: $lairError; url=$lairUri');
      try {
        return await launchUrl(
          lairUri,
          mode: LaunchMode.externalApplication,
        );
      } catch (_) {
        return false;
      }
    }
  }
}

// ============================================================================
// FCM Background Handler
// ============================================================================

@pragma('vm:entry-point')
Future<void> lairFcmBackgroundHandler(RemoteMessage lairMessage) async {
  debugPrint("Spin ID: ${lairMessage.messageId}");
  debugPrint("Spin Data: ${lairMessage.data}");
}

// ============================================================================
// LairDeviceProfile (бывший DressRetroDeviceProfile)
// ============================================================================

class LairDeviceProfile {
  String? lairDeviceId;
  String? lairSessionId = 'wheel-one-off';
  String? lairPlatformKind;
  String? lairOsBuild;
  String? lairAppVersion;
  String? lairLocaleCode;
  String? lairTimezoneName;
  bool lairPushEnabled = true;

  Future<void> lairInitialize() async {
    final DeviceInfoPlugin lairInfoPlugin = DeviceInfoPlugin();

    if (Platform.isAndroid) {
      final AndroidDeviceInfo lairAndroidInfo =
      await lairInfoPlugin.androidInfo;
      lairDeviceId = lairAndroidInfo.id;
      lairPlatformKind = 'android';
      lairOsBuild = lairAndroidInfo.version.release;
    } else if (Platform.isIOS) {
      final IosDeviceInfo lairIosInfo = await lairInfoPlugin.iosInfo;
      lairDeviceId = lairIosInfo.identifierForVendor;
      lairPlatformKind = 'ios';
      lairOsBuild = lairIosInfo.systemVersion;
    }

    final PackageInfo lairPackageInfo = await PackageInfo.fromPlatform();
    lairAppVersion = lairPackageInfo.version;
    lairLocaleCode = Platform.localeName.split('_').first;
    lairTimezoneName = LairTimezone.local.name;
    lairSessionId = 'wheel-${DateTime.now().millisecondsSinceEpoch}';
  }

  Map<String, dynamic> lairAsMap({String? lairFcmToken}) => <String, dynamic>{
    'fcm_token': lairFcmToken ?? 'missing_token',
    'device_id': lairDeviceId ?? 'missing_id',
    'app_name': 'joiler',
    'instance_id': lairSessionId ?? 'missing_session',
    'platform': lairPlatformKind ?? 'missing_system',
    'os_version': lairOsBuild ?? 'missing_build',
    'app_version': lairAppVersion ?? 'missing_app',
    'language': lairLocaleCode ?? 'en',
    'timezone': lairTimezoneName ?? 'UTC',
    'push_enabled': lairPushEnabled,
    "fthcashier": "true"
  };
}

// ============================================================================
// AppsFlyer шпион: тут можно подключить при необходимости (оставляем как есть)
// ============================================================================

// ============================================================================
// Мост для FCM токена: LairFcmBridge (бывший DressRetroFcmBridge)
// ============================================================================

class LairFcmBridge {
  final LairLogger lairLog = const LairLogger();
  String? lairToken;
  final List<void Function(String)> lairWaiters = <void Function(String)>[];

  String? get lairCurrentToken => lairToken;

  LairFcmBridge() {
    const MethodChannel('com.example.fcm/token')
        .setMethodCallHandler((MethodCall lairCall) async {
      if (lairCall.method == 'setToken') {
        final String lairTokenString = lairCall.arguments as String;
        if (lairTokenString.isNotEmpty) {
          lairSetToken(lairTokenString);
        }
      }
    });

    lairRestoreToken();
  }

  Future<void> lairRestoreToken() async {
    try {
      final SharedPreferences lairPrefs = await SharedPreferences.getInstance();
      final String? lairCached = lairPrefs.getString(lairMetrCachedFcmKey);
      if (lairCached != null && lairCached.isNotEmpty) {
        lairSetToken(lairCached, lairNotify: false);
      }
    } catch (_) {}
  }

  Future<void> lairPersistToken(String lairNewToken) async {
    try {
      final SharedPreferences lairPrefs = await SharedPreferences.getInstance();
      await lairPrefs.setString(lairMetrCachedFcmKey, lairNewToken);
    } catch (_) {}
  }

  void lairSetToken(
      String lairNewToken, {
        bool lairNotify = true,
      }) {
    lairToken = lairNewToken;
    lairPersistToken(lairNewToken);
    if (lairNotify) {
      for (final void Function(String) lairCallback
      in List<void Function(String)>.from(lairWaiters)) {
        try {
          lairCallback(lairNewToken);
        } catch (lairErr) {
          lairLog.lairLogWarn('fcm waiter error: $lairErr');
        }
      }
      lairWaiters.clear();
    }
  }

  Future<void> lairWaitForToken(
      Function(String lairTokenValue) lairOnToken,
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

      lairWaiters.add(lairOnToken);
    } catch (lairErr) {
      lairLog.lairLogError('wheelWaitToken error: $lairErr');
    }
  }
}

// ============================================================================
// LAIR Loader — слово "LAIR", буквы жёлтые, появляются сверху по буквенно
// и исчезают через 7 секунд (управляется во вью)
// ============================================================================

class LairLoader extends StatefulWidget {
  const LairLoader({Key? key}) : super(key: key);

  @override
  State<LairLoader> createState() => _LairLoaderState();
}

class _LairLoaderState extends State<LairLoader>
    with SingleTickerProviderStateMixin {
  static const String _lairText = 'LAIR';
  int _lairVisibleLetters = 0;
  Timer? _lairLetterTimer;
  late AnimationController _lairController;
  late Animation<double> _lairSlideAnimation;

  @override
  void initState() {
    super.initState();
    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Colors.black,
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
    ));
    _lairController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );
    _lairSlideAnimation =
        Tween<double>(begin: -1.0, end: 0.0).animate(CurvedAnimation(
          parent: _lairController,
          curve: Curves.easeOutCubic,
        ));

    const Duration totalDuration = Duration(seconds: 4);
    final int stepMillis =
    (totalDuration.inMilliseconds ~/ _lairText.length);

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
    const Color backgroundColor = Color(0xFF05071B);
    return Container(
      color: backgroundColor,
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
// Статистика (LairFinalUrl / LairPostStat) — строки не меняем
// ============================================================================

Future<String> lairFinalUrl(
    String lairStartUrl, {
      int lairMaxHops = 10,
    }) async {
  final HttpClient lairClient = HttpClient();

  try {
    Uri lairCurrentUri = Uri.parse(lairStartUrl);

    for (int lairI = 0; lairI < lairMaxHops; lairI++) {
      final HttpClientRequest lairRequest =
      await lairClient.getUrl(lairCurrentUri);
      lairRequest.followRedirects = false;
      final HttpClientResponse lairResponse = await lairRequest.close();

      if (lairResponse.isRedirect) {
        final String? lairLoc =
        lairResponse.headers.value(HttpHeaders.locationHeader);
        if (lairLoc == null || lairLoc.isEmpty) break;

        final Uri lairNextUri = Uri.parse(lairLoc);
        lairCurrentUri = lairNextUri.hasScheme
            ? lairNextUri
            : lairCurrentUri.resolveUri(lairNextUri);
        continue;
      }

      return lairCurrentUri.toString();
    }

    return lairCurrentUri.toString();
  } catch (lairError) {
    debugPrint('wheelFinalUrl error: $lairError');
    return lairStartUrl;
  } finally {
    lairClient.close(force: true);
  }
}

Future<void> lairPostStat({
  required String lairEvent,
  required int lairTimeStart,
  required String lairUrl,
  required int lairTimeFinish,
  required String lairAppSid,
  int? lairFirstPageTs,
}) async {
  try {
    final String lairResolvedUrl = await lairFinalUrl(lairUrl);
    final Map<String, dynamic> lairPayload = <String, dynamic>{
      'event': lairEvent,
      'timestart': lairTimeStart,
      'timefinsh': lairTimeFinish,
      'url': lairResolvedUrl,
      'appleID': '6755681349',
      'open_count': '$lairAppSid/$lairTimeStart',
    };

    debugPrint('wheelStat $lairPayload');

    final http.Response lairResp = await http.post(
      Uri.parse('$lairMetrStatEndpoint/$lairAppSid'),
      headers: <String, String>{
        'Content-Type': 'application/json',
      },
      body: jsonEncode(lairPayload),
    );

    debugPrint('wheelStat resp=${lairResp.statusCode} body=${lairResp.body}');
  } catch (lairError) {
    debugPrint('wheelPostStat error: $lairError');
  }
}

// ============================================================================
// WebView-экран: LairTableView (бывший DressRetroTableView)
// ============================================================================

class LairTableView extends StatefulWidget with WidgetsBindingObserver {
  String lairStartingUrl;
  LairTableView(this.lairStartingUrl, {super.key});

  @override
  State<LairTableView> createState() => _LairTableViewState(lairStartingUrl);
}

class _LairTableViewState extends State<LairTableView>
    with WidgetsBindingObserver {
  _LairTableViewState(this.lairCurrentUrl);

  final LairVault lairVaultInstance = LairVault();

  late InAppWebViewController lairWebViewController;
  String? lairPushToken;
  final LairDeviceProfile lairDeviceProfileInstance = LairDeviceProfile();

  bool lairOverlayBusy = true; // показываем лоадер при старте
  String lairCurrentUrl;
  DateTime? lairLastPausedAt;

  bool lairLoadedOnceSent = false;
  int? lairFirstPageTimestamp;
  int lairStartLoadTimestamp = 0;

  final Set<String> lairExternalHosts = <String>{
    't.me',
    'telegram.me',
    'telegram.dog',
    'wa.me',
    'api.whatsapp.com',
    'chat.whatsapp.com',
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

  final Set<String> lairExternalSchemes = <String>{
    'tg',
    'telegram',
    'whatsapp',
    'bnl',
    'fb-messenger',
    'sgnl',
    'tel',
    'mailto',
  };

  Timer? lairLoaderHideTimer;

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addObserver(this);
    FirebaseMessaging.onBackgroundMessage(lairFcmBackgroundHandler);

    lairFirstPageTimestamp = DateTime.now().millisecondsSinceEpoch;

    lairInitPushAndGetToken();
    lairDeviceProfileInstance.lairInitialize();
    lairWireForegroundPushHandlers();
    lairBindPlatformNotificationTap();

    // Снять loader через 7 секунд
    lairLoaderHideTimer = Timer(const Duration(seconds: 7), () {
      if (!mounted) return;
      setState(() {
        lairOverlayBusy = false;
      });
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    lairLoaderHideTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState lairState) {
    if (lairState == AppLifecycleState.paused) {
      lairLastPausedAt = DateTime.now();
    }
    if (lairState == AppLifecycleState.resumed) {
      if (Platform.isIOS && lairLastPausedAt != null) {
        final DateTime lairNow = DateTime.now();
        final Duration lairDrift = lairNow.difference(lairLastPausedAt!);
        if (lairDrift > const Duration(minutes: 25)) {
          lairForceReloadToLobby();
        }
      }
      lairLastPausedAt = null;
    }
  }

  void lairForceReloadToLobby() {
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((Duration lairDuration) {
      if (!mounted) return;
      // Здесь можно вернуть в лобби (MafiaHarbor / CaptainHarbor / BillHarbor),
      // если нужно.
    });
  }

  // --------------------------------------------------------------------------
  // Push / FCM
  // --------------------------------------------------------------------------

  void lairWireForegroundPushHandlers() {
    FirebaseMessaging.onMessage.listen((RemoteMessage lairMsg) {
      if (lairMsg.data['uri'] != null) {
        lairNavigateTo(lairMsg.data['uri'].toString());
      } else {
        lairReturnToCurrentUrl();
      }
    });

    FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage lairMsg) {
      if (lairMsg.data['uri'] != null) {
        lairNavigateTo(lairMsg.data['uri'].toString());
      } else {
        lairReturnToCurrentUrl();
      }
    });
  }

  void lairNavigateTo(String lairNewUrl) async {
    await lairWebViewController.loadUrl(
      urlRequest: URLRequest(url: WebUri(lairNewUrl)),
    );
  }

  void lairReturnToCurrentUrl() async {
    Future<void>.delayed(const Duration(seconds: 3), () {
      lairWebViewController.loadUrl(
        urlRequest: URLRequest(url: WebUri(lairCurrentUrl)),
      );
    });
  }

  Future<void> lairInitPushAndGetToken() async {
    final FirebaseMessaging lairFm = FirebaseMessaging.instance;
    await lairFm.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );
    lairPushToken = await lairFm.getToken();
  }

  // --------------------------------------------------------------------------
  // Привязка канала: тап по уведомлению из native
  // --------------------------------------------------------------------------

  void lairBindPlatformNotificationTap() {
    MethodChannel('com.example.fcm/notification')
        .setMethodCallHandler((MethodCall lairCall) async {
      if (lairCall.method == "onNotificationTap") {
        final Map<String, dynamic> lairPayload =
        Map<String, dynamic>.from(lairCall.arguments);
        debugPrint("URI from platform tap: ${lairPayload['uri']}");
        final String? lairUriString = lairPayload["uri"]?.toString();
        if (lairUriString != null && !lairUriString.contains("Нет URI")) {
          Navigator.pushAndRemoveUntil(
            context,
            MaterialPageRoute<Widget>(
              builder: (BuildContext lairContext) =>
                  LairTableView(lairUriString),
            ),
                (Route<dynamic> lairRoute) => false,
          );
        }
      }
    });
  }

  // --------------------------------------------------------------------------
  // UI
  // --------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    lairBindPlatformNotificationTap();

    final bool lairIsDark =
        MediaQuery.of(context).platformBrightness == Brightness.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(

      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          children: <Widget>[
            InAppWebView(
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
              ),
              initialUrlRequest: URLRequest(
                url: WebUri(lairCurrentUrl),
              ),
              onWebViewCreated: (InAppWebViewController lairController) {
                lairWebViewController = lairController;

                lairWebViewController.addJavaScriptHandler(
                  handlerName: 'onServerResponse',
                  callback: (List<dynamic> lairArgs) {
                    lairVaultInstance.lairLoggerInstance
                        .lairLogInfo("JS Args: $lairArgs");
                    try {
                      return lairArgs.reduce(
                              (dynamic lairV, dynamic lairE) => lairV + lairE);
                    } catch (_) {
                      return lairArgs.toString();
                    }
                  },
                );
              },
              onLoadStart: (
                  InAppWebViewController lairController,
                  Uri? lairUri,
                  ) async {
                lairStartLoadTimestamp = DateTime.now().millisecondsSinceEpoch;

                if (lairUri != null) {
                  if (LairKit.lairLooksLikeBareMail(lairUri)) {
                    try {
                      await lairController.stopLoading();
                    } catch (_) {}
                    final Uri lairMailto = LairKit.lairToMailto(lairUri);
                    await LairLinker.lairOpen(
                      LairKit.lairGmailize(lairMailto),
                    );
                    return;
                  }

                  final String lairScheme = lairUri.scheme.toLowerCase();
                  if (lairScheme != 'http' && lairScheme != 'https') {
                    try {
                      await lairController.stopLoading();
                    } catch (_) {}
                  }
                }
              },
              onLoadStop: (
                  InAppWebViewController lairController,
                  Uri? lairUri,
                  ) async {
                await lairController.evaluateJavascript(
                  source: "console.log('Hello from Roulette JS!');",
                );

                setState(() {
                  lairCurrentUrl = lairUri?.toString() ?? lairCurrentUrl;
                });

                Future<void>.delayed(const Duration(seconds: 20), () {
                  lairSendLoadedOnce();
                });
              },
              shouldOverrideUrlLoading: (
                  InAppWebViewController lairController,
                  NavigationAction lairNav,
                  ) async {
                final Uri? lairUri = lairNav.request.url;
                if (lairUri == null) {
                  return NavigationActionPolicy.ALLOW;
                }

                if (LairKit.lairLooksLikeBareMail(lairUri)) {
                  final Uri lairMailto = LairKit.lairToMailto(lairUri);
                  await LairLinker.lairOpen(
                    LairKit.lairGmailize(lairMailto),
                  );
                  return NavigationActionPolicy.CANCEL;
                }

                final String lairScheme = lairUri.scheme.toLowerCase();

                if (lairScheme == 'mailto') {
                  await LairLinker.lairOpen(
                    LairKit.lairGmailize(lairUri),
                  );
                  return NavigationActionPolicy.CANCEL;
                }

                if (lairScheme == 'tel') {
                  await launchUrl(
                    lairUri,
                    mode: LaunchMode.externalApplication,
                  );
                  return NavigationActionPolicy.CANCEL;
                }

                final String lairHost = lairUri.host.toLowerCase();
                final bool lairIsSocial =
                    lairHost.endsWith('facebook.com') ||
                        lairHost.endsWith('instagram.com') ||
                        lairHost.endsWith('twitter.com') ||
                        lairHost.endsWith('x.com');

                if (lairIsSocial) {
                  await LairLinker.lairOpen(lairUri);
                  return NavigationActionPolicy.CANCEL;
                }

                if (lairIsExternalDestination(lairUri)) {
                  final Uri lairMapped = lairMapExternalToHttp(lairUri);
                  await LairLinker.lairOpen(lairMapped);
                  return NavigationActionPolicy.CANCEL;
                }

                if (lairScheme != 'http' && lairScheme != 'https') {
                  return NavigationActionPolicy.CANCEL;
                }

                return NavigationActionPolicy.ALLOW;
              },
              onCreateWindow: (
                  InAppWebViewController lairController,
                  CreateWindowAction lairReq,
                  ) async {
                final Uri? lairUrl = lairReq.request.url;
                if (lairUrl == null) return false;

                if (LairKit.lairLooksLikeBareMail(lairUrl)) {
                  final Uri lairMail = LairKit.lairToMailto(lairUrl);
                  await LairLinker.lairOpen(
                    LairKit.lairGmailize(lairMail),
                  );
                  return false;
                }

                final String lairScheme = lairUrl.scheme.toLowerCase();

                if (lairScheme == 'mailto') {
                  await LairLinker.lairOpen(
                    LairKit.lairGmailize(lairUrl),
                  );
                  return false;
                }

                if (lairScheme == 'tel') {
                  await launchUrl(
                    lairUrl,
                    mode: LaunchMode.externalApplication,
                  );
                  return false;
                }

                final String lairHost = lairUrl.host.toLowerCase();
                final bool lairIsSocial =
                    lairHost.endsWith('facebook.com') ||
                        lairHost.endsWith('instagram.com') ||
                        lairHost.endsWith('twitter.com') ||
                        lairHost.endsWith('x.com');

                if (lairIsSocial) {
                  await LairLinker.lairOpen(lairUrl);
                  return false;
                }

                if (lairIsExternalDestination(lairUrl)) {
                  final Uri lairMapped = lairMapExternalToHttp(lairUrl);
                  await LairLinker.lairOpen(lairMapped);
                  return false;
                }

                if (lairScheme == 'http' || lairScheme == 'https') {
                  lairController.loadUrl(
                    urlRequest:
                    URLRequest(url: WebUri(lairUrl.toString())),
                  );
                }

                return false;
              },
            ),
            if (lairOverlayBusy)
              const Positioned.fill(
                child: LairLoader(), // ЗДЕСЬ ЗАМЕНЁН loader: LAIR буквы
              ),
          ],
        ),
      ),
    );
  }

  // ========================================================================
  // Внешние “столы” (протоколы/мессенджеры/соцсети)
  // ========================================================================

  bool lairIsExternalDestination(Uri lairUri) {
    final String lairScheme = lairUri.scheme.toLowerCase();
    if (lairExternalSchemes.contains(lairScheme)) {
      return true;
    }

    if (lairScheme == 'http' || lairScheme == 'https') {
      final String lairHost = lairUri.host.toLowerCase();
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

  Uri lairMapExternalToHttp(Uri lairUri) {
    final String lairScheme = lairUri.scheme.toLowerCase();

    if (lairScheme == 'tg' || lairScheme == 'telegram') {
      final Map<String, String> lairQp = lairUri.queryParameters;
      final String? lairDomain = lairQp['domain'];
      if (lairDomain != null && lairDomain.isNotEmpty) {
        return Uri.https('t.me', '/$lairDomain', <String, String>{
          if (lairQp['start'] != null) 'start': lairQp['start']!,
        });
      }
      final String lairPath = lairUri.path.isNotEmpty ? lairUri.path : '';
      return Uri.https(
        't.me',
        '/$lairPath',
        lairUri.queryParameters.isEmpty ? null : lairUri.queryParameters,
      );
    }

    if (lairScheme == 'whatsapp') {
      final Map<String, String> lairQp = lairUri.queryParameters;
      final String? lairPhone = lairQp['phone'];
      final String? lairText = lairQp['text'];
      if (lairPhone != null && lairPhone.isNotEmpty) {
        return Uri.https(
          'wa.me',
          '/${LairKit.lairDigitsOnly(lairPhone)}',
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

    if (lairScheme == 'bnl') {
      final String lairNewPath = lairUri.path.isNotEmpty ? lairUri.path : '';
      return Uri.https(
        'bnl.com',
        '/$lairNewPath',
        lairUri.queryParameters.isEmpty ? null : lairUri.queryParameters,
      );
    }

    return lairUri;
  }

  Future<void> lairSendLoadedOnce() async {
    if (lairLoadedOnceSent) {
      debugPrint('Wheel Loaded already sent, skip');
      return;
    }

    final int lairNow = DateTime.now().millisecondsSinceEpoch;

    // тут, как и было, можешь добавить lairPostStat при необходимости

    lairLoadedOnceSent = true;
  }
}