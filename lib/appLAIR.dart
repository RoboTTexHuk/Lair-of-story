import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import 'main.dart';

class LairHelpLite extends StatefulWidget {
  const LairHelpLite({super.key});

  @override
  State<LairHelpLite> createState() => _LairHelpLiteState();
}

class _LairHelpLiteState extends State<LairHelpLite> {
  InAppWebViewController? lairWebViewController;
  bool lairLoading = true;
  Timer? lairLoaderTimer;

  Future<bool> lairGoBackInWebViewIfPossible() async {
    if (lairWebViewController == null) return false;
    try {
      final bool lairCanBack = await lairWebViewController!.canGoBack();
      if (lairCanBack) {
        await lairWebViewController!.goBack();
        return true;
      }
    } catch (_) {}
    return false;
  }

  @override
  void initState() {
    super.initState();

    // Автоматически скрываем лоадер через 7 секунд
    lairLoaderTimer = Timer(const Duration(seconds: 7), () {
      if (!mounted) return;
      setState(() {
        lairLoading = false;
      });
    });
  }

  @override
  void dispose() {
    lairLoaderTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return WillPopScope(
      onWillPop: () async {
        final bool lairHandled = await lairGoBackInWebViewIfPossible();
        return lairHandled ? false : false;
      },
      child: Scaffold(
        backgroundColor: Colors.black,

        body: SafeArea(
          child: Stack(
            children: <Widget>[
              InAppWebView(
                initialFile: 'assets/la.html',
                initialSettings: InAppWebViewSettings(
                  javaScriptEnabled: true,
                  supportZoom: false,
                  disableHorizontalScroll: false,
                  disableVerticalScroll: false,
                  transparentBackground: true,
                  mediaPlaybackRequiresUserGesture: false,
                  disableDefaultErrorPage: true,
                  allowsInlineMediaPlayback: true,
                  allowsPictureInPictureMediaPlayback: true,
                  useOnDownloadStart: true,
                  javaScriptCanOpenWindowsAutomatically: true,
                ),
                onWebViewCreated:
                    (InAppWebViewController lairController) {
                  lairWebViewController = lairController;
                },
                onLoadStart: (
                    InAppWebViewController lairController,
                    Uri? lairUrl,
                    ) {
                  setState(() => lairLoading = true);
                },
                onLoadStop: (
                    InAppWebViewController lairController,
                    Uri? lairUrl,
                    ) async {
                  // Если страница успела загрузиться раньше 7 секунд — тоже убираем лоадер
                  if (!mounted) return;
                  setState(() => lairLoading = false);
                },
                onLoadError: (
                    InAppWebViewController lairController,
                    Uri? lairUrl,
                    int lairCode,
                    String lairMessage,
                    ) {
                  if (!mounted) return;
                  setState(() => lairLoading = false);
                },
              ),
              if (lairLoading)
                const Positioned.fill(
                  child: IgnorePointer(
                    ignoring: true,
                    child: LairLoader(),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// LAIR loader: жёлтые буквы "LAIR" появляются сверху по буквенно,
// лоадер сам снимается через 7 секунд (таймер в LairHelpLite)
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
  late AnimationController _lairSlideController;
  late Animation<double> _lairSlideAnimation;

  @override
  void initState() {
    super.initState();

    _lairSlideController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );

    _lairSlideAnimation =
        Tween<double>(begin: -1.0, end: 0.0).animate(
          CurvedAnimation(
            parent: _lairSlideController,
            curve: Curves.easeOutCubic,
          ),
        );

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
        _lairSlideController.forward(from: 0);
      },
    );
  }

  @override
  void dispose() {
    _lairLetterTimer?.cancel();
    _lairSlideController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const Color lairBackgroundColor = Colors.black;

    return Container(
      color: lairBackgroundColor,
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
                      children: List<Widget>.generate(
                        _lairText.length,
                            (int index) {
                          final bool visible =
                              index < _lairVisibleLetters;
                          return AnimatedOpacity(
                            duration:
                            const Duration(milliseconds: 200),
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
                        },
                      ),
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