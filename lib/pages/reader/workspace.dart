part of 'reader.dart';

/// Identity includes the source: two sources may assign the same comic ID.
class ReaderSession {
  ReaderSession({
    required this.sourceKey,
    required this.id,
    required this.title,
    this.cover = '',
    this.ep,
    this.page,
    this.group,
    this.props,
  });

  final String sourceKey;
  final String id;
  String title;
  String cover;
  int? ep;
  int? page;
  int? group;
  ReaderProps? props;
  int revision = 0;
  bool warm = false;
  DateTime lastActive = DateTime.now();

  String get identity => jsonEncode([sourceKey, id]);

  Map<String, dynamic> toJson() => {
    'source': sourceKey,
    'id': id,
    'title': title,
    'cover': cover,
    'ep': ep,
    'page': page,
    'group': group,
  };

  static ReaderSession? fromJson(Object? value) {
    if (value is! Map ||
        value['source'] is! String ||
        value['id'] is! String ||
        (value['source'] as String).isEmpty ||
        (value['id'] as String).isEmpty) {
      return null;
    }
    int? positive(Object? v) => v is int && v > 0 ? v : null;
    return ReaderSession(
      sourceKey: value['source'] as String,
      id: value['id'] as String,
      title: value['title'] is String
          ? value['title'] as String
          : value['id'] as String,
      cover: value['cover'] is String ? value['cover'] as String : '',
      ep: positive(value['ep']),
      page: positive(value['page']),
      group: positive(value['group']),
    );
  }
}

/// Owns the open comic list independently of browser routes. A nested
/// navigator hosts the persistent reader UI; a transparent root route handles
/// system back and lets unrelated root routes (authentication, links) cover it.
class ReaderSessions extends ChangeNotifier {
  ReaderSessions({
    this.storage,
    ReaderWorkspacePreferences? preferences,
    DateTime Function()? clock,
  }) : _preferences = preferences ?? appdata.settings.readerWorkspace,
       _followGlobalPreferences = preferences == null,
       _now = clock ?? DateTime.now {
    if (_followGlobalPreferences) {
      appdata.settings.addListener(_settingsChanged);
    }
  }

  static ReaderSessions? current;

  File? storage;
  ReaderWorkspacePreferences _preferences;
  final bool _followGlobalPreferences;
  final DateTime Function() _now;
  ReaderWorkspacePreferences get preferences => _preferences;
  bool? _sidebarOverride;
  bool get sidebarOpen => _sidebarOverride ?? _preferences.sidebarOpenByDefault;
  Duration get _idleTimeout => Duration(minutes: _preferences.idleMinutes);
  final List<ReaderSession> _sessions = [];
  List<ReaderSession> get sessions => List.unmodifiable(_sessions);
  ReaderSession? active;
  final navigatorKey = GlobalKey<NavigatorState>();
  late final NavigatorObserver observer = _ReaderRootObserver(this);
  Route<void>? _route;
  Route<dynamic>? _rootTop;
  Future<void>? _routeCompletion;
  bool get visible => _route != null && identical(_rootTop, _route);
  bool _disposed = false;
  bool _notificationPending = false;
  bool _restored = false;
  Timer? _saveTimer;
  Timer? _idleTimer;
  Future<void> _writes = Future.value();
  bool _isFullscreen = false;
  bool _fullscreenBusy = false;
  bool? _entryWasPortrait;
  bool _switcherOpen = false;

  /// Use the reader's navigator while reading, and the root navigator while
  /// browsing. Only one switcher can be open at any time.
  Future<void> openSwitcher() async {
    if (_disposed || _switcherOpen || _sessions.isEmpty) return;
    final nav = visible
        ? navigatorKey.currentState
        : App.rootNavigatorKey.currentState;
    if (nav == null) return;
    _switcherOpen = true;
    _changed(save: false);
    try {
      await showSideBar(
        nav.context,
        _ReaderSessionList(sessions: this, modal: true),
        width: 360,
      );
    } finally {
      _switcherOpen = false;
      _changed(save: false);
    }
  }

  void setFloatingPosition({required bool right, required double fraction}) {
    final next = preferences.copyWith(
      floatingButtonRight: right,
      floatingButtonFraction: fraction.clamp(0.0, 1.0).toDouble(),
    );
    if (_followGlobalPreferences) {
      appdata.settings.readerWorkspace = next;
      unawaited(appdata.saveData(false));
    } else {
      updatePreferences(next);
    }
  }

  void _settingsChanged() =>
      updatePreferences(appdata.settings.readerWorkspace);

  /// Apply device settings immediately, without closing any tabs.
  void updatePreferences(ReaderWorkspacePreferences preferences) {
    if (_disposed || preferences == _preferences) return;
    final before = _preferences;
    _preferences = preferences;
    if (before.sidebarOpenByDefault != preferences.sidebarOpenByDefault) {
      _sidebarOverride = null;
    }
    _trimWarm();
    _scheduleIdleTimer();
    // Clearing the saved snapshot when restoration is disabled prevents old
    // tabs from unexpectedly reappearing after re-enabling it.
    if (before.restoreTabs != preferences.restoreTabs) {
      unawaited(flush());
    }
    _changed(save: false);
  }

  void toggleSidebar() {
    _sidebarOverride = !sidebarOpen;
    _changed(save: false);
  }

  void _changed({bool save = true}) {
    if (_disposed) return;
    if (save && storage != null && _preferences.restoreTabs) {
      _saveTimer?.cancel();
      _saveTimer = Timer(const Duration(milliseconds: 500), () {
        unawaited(flush());
      });
    }
    // Progress callbacks can run during layout/reader initialization.
    if (_notificationPending) return;
    _notificationPending = true;
    scheduleMicrotask(() {
      _notificationPending = false;
      if (!_disposed) notifyListeners();
    });
  }

  Future<void> restore() async {
    if (_restored || _disposed) return;
    _restored = true;
    if (storage == null) return;
    if (!_preferences.restoreTabs) {
      await flush();
      return;
    }
    try {
      if (!await storage!.exists()) return;
      final data = jsonDecode(await storage!.readAsString());
      if (_disposed ||
          !_preferences.restoreTabs ||
          data is! Map ||
          data['sessions'] is! List) {
        return;
      }
      for (final value in data['sessions'] as List) {
        final session = ReaderSession.fromJson(value);
        if (session != null &&
            !_sessions.any((s) => s.identity == session.identity)) {
          _sessions.add(session);
        }
      }
      active ??=
          _sessions.where((s) => s.identity == data['active']).firstOrNull ??
          _sessions.firstOrNull;
      _changed(save: false);
    } catch (error, stack) {
      Log.error('Reader sessions', error, stack);
    }
  }

  Future<void> flush() {
    _saveTimer?.cancel();
    _saveTimer = null;
    if (storage == null) return Future.value();
    final snapshot = jsonEncode({
      'sessions': _preferences.restoreTabs
          ? _sessions.map((s) => s.toJson()).toList()
          : <Map<String, dynamic>>[],
      'active': _preferences.restoreTabs ? active?.identity : null,
    });
    _writes = _writes.then((_) async {
      try {
        await atomicWriteString(storage!, snapshot);
      } catch (error, stack) {
        Log.error('Reader sessions', error, stack);
      }
    });
    return _writes;
  }

  /// Select an existing session rather than creating a second reader for it.
  /// Explicit chapter/thumbnail links can deliberately reposition the tab.
  ReaderSession add(ReaderSession request, {bool jump = false}) {
    final existing = _sessions
        .where((s) => s.identity == request.identity)
        .firstOrNull;
    final session = existing ?? request;
    if (existing == null) {
      _sessions.add(session);
    } else {
      if (session.props == null && request.props != null) {
        session.props = request.props;
        session.title = request.title;
        session.cover = request.cover;
      }
      if (jump) {
        session.ep = request.ep;
        session.page = request.page;
        session.group = request.group;
        session.props = request.props ?? session.props;
        session.revision++;
      }
    }
    select(session);
    return session;
  }

  void select(ReaderSession session) {
    if (!_sessions.contains(session)) return;
    active?.lastActive = _now();
    active = session;
    session.lastActive = _now();
    session.warm = true;
    _trimWarm();
    _scheduleIdleTimer();
    _changed();
  }

  void next({bool reverse = false}) {
    if (_sessions.length < 2) return;
    final i = _sessions.indexOf(active!);
    select(_sessions[(i + (reverse ? -1 : 1)) % _sessions.length]);
  }

  void _trimWarm() {
    if (_disposed) return;
    final now = _now();
    final candidates =
        _sessions
            .where((s) => s.warm && !(visible && identical(s, active)))
            .toList()
          ..sort((a, b) => a.lastActive.compareTo(b.lastActive));
    var warmCount = _sessions.where((s) => s.warm).length;
    var changed = false;
    // Idle release is independent of the optional resident-count limit.
    // The selected tab is never evicted while its workspace is visible.
    for (final s in candidates) {
      if (_preferences.releaseIdleReaders &&
          now.difference(s.lastActive) >= _idleTimeout) {
        s.warm = false;
        warmCount--;
        changed = true;
      }
    }
    final limit = _preferences.maxResidentReaders;
    if (limit > 0) {
      for (final s in candidates) {
        if (warmCount <= limit) break;
        if (!s.warm || identical(s, active)) continue;
        s.warm = false;
        warmCount--;
        changed = true;
      }
    }
    if (changed) _changed(save: false);
  }

  /// Schedule the next actual deadline, rather than keeping a periodic timer
  /// running when idle release is disabled or no inactive reader exists.
  void _scheduleIdleTimer() {
    _idleTimer?.cancel();
    _idleTimer = null;
    if (_disposed || !_preferences.releaseIdleReaders) return;
    DateTime? next;
    for (final session in _sessions) {
      if (!session.warm || (visible && identical(session, active))) continue;
      final deadline = session.lastActive.add(_idleTimeout);
      if (next == null || deadline.isBefore(next)) next = deadline;
    }
    if (next == null) return;
    final remaining = next.difference(_now());
    _idleTimer = Timer(remaining.isNegative ? Duration.zero : remaining, () {
      _trimWarm();
      _scheduleIdleTimer();
    });
  }

  void close(ReaderSession session) {
    final index = _sessions.indexOf(session);
    if (index == -1) return;
    _sessions.removeAt(index);
    if (identical(active, session)) {
      active = null;
      if (_sessions.isNotEmpty) {
        select(_sessions[math.min(index, _sessions.length - 1)]);
      }
    }
    if (_sessions.isEmpty) {
      _sidebarOverride = null;
      browse();
    }
    _scheduleIdleTimer();
    _changed();
  }

  void progress(ReaderSession session, int revision, History history) {
    if (!_sessions.contains(session) || session.revision != revision) return;
    if (session.ep == history.ep &&
        session.page == history.page &&
        session.group == history.group) {
      return;
    }
    session.ep = history.ep;
    session.page = history.page;
    session.group = history.group;
    _changed();
  }

  void loaded(ReaderSession session, int revision, ReaderProps props) {
    if (!_sessions.contains(session) || session.revision != revision) return;
    session.props = props;
    session.title = props.name;
    session.cover = props.history.cover;
    _changed();
  }

  Future<void> show() {
    final root = App.rootNavigatorKey.currentState;
    if (root == null || _sessions.isEmpty) return Future.value();
    if (active != null) select(active!);
    if (visible) return _routeCompletion ?? Future.value();
    final previous = _route;
    if (previous != null && previous.isActive) root.removeRoute(previous);
    _entryWasPortrait =
        MediaQuery.orientationOf(root.context) == Orientation.portrait;
    final route = PageRouteBuilder<void>(
      opaque: false,
      transitionDuration: Duration.zero,
      reverseTransitionDuration: Duration.zero,
      pageBuilder: (context, animation, secondaryAnimation) => PopScope<void>(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) handleBack();
        },
        child: const SizedBox.expand(),
      ),
    );
    _route = route;
    _routeCompletion = root.push<void>(route).whenComplete(() {
      if (identical(_route, route)) {
        _route = null;
        _routeCompletion = null;
        _changed(save: false);
      }
    });
    return _routeCompletion!;
  }

  void browse() {
    // A panel must not remain open when returning from the library.
    navigatorKey.currentState?.popUntil((r) => r.isFirst);
    final route = _route;
    final root = App.rootNavigatorKey.currentState;
    if (route != null && root != null && route.isActive) {
      if (route.isCurrent) {
        root.pop();
      } else {
        root.removeRoute(route);
      }
    }
    unawaited(flush());
  }

  bool handleBack() {
    if (!visible) return false;
    final nav = navigatorKey.currentState;
    if (nav != null && nav.canPop()) {
      unawaited(nav.maybePop());
    } else {
      browse();
    }
    return true;
  }

  void _topChanged(Route<dynamic> top) {
    final wasVisible = visible;
    _rootTop = top;
    if (wasVisible && !visible) {
      active?.lastActive = _now();
      if (_isFullscreen) unawaited(_setFullscreen(false));
      unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
      PaintingBinding.instance.imageCache.maximumSizeBytes = 100 << 20;
      if (App.isAndroid &&
          ReaderOrientationMemory.restoresOnExit &&
          _entryWasPortrait != null) {
        unawaited(
          ReaderOrientationSystem.restore(wasPortrait: _entryWasPortrait!),
        );
      }
      unawaited(flush());
    }
    if (wasVisible != visible) {
      if (visible && active != null) {
        // A selected reader may have been released while a root route covered
        // the workspace. Resume it even if the user returns via system Back.
        active!.warm = true;
        active!.lastActive = _now();
        _trimWarm();
      }
      _scheduleIdleTimer();
      _changed(save: false);
    }
  }

  Future<void> toggleFullscreen() => _setFullscreen(!_isFullscreen);

  Future<void> _setFullscreen(bool fullscreen) async {
    if (!App.isDesktop || _fullscreenBusy || _isFullscreen == fullscreen) {
      return;
    }
    _fullscreenBusy = true;
    try {
      await windowManager.setFullScreen(fullscreen);
      _isFullscreen = fullscreen;
      final context = App.rootNavigatorKey.currentContext;
      if (context != null && context.mounted) {
        WindowFrame.of(context).setWindowFrame(!fullscreen);
      }
    } catch (error, stack) {
      Log.error('Reader fullscreen', error, stack);
    } finally {
      _fullscreenBusy = false;
      if (_isFullscreen && !visible) unawaited(_setFullscreen(false));
    }
  }

  @override
  void dispose() {
    _disposed = true;
    if (_followGlobalPreferences) {
      appdata.settings.removeListener(_settingsChanged);
    }
    _saveTimer?.cancel();
    _idleTimer?.cancel();
    if (identical(current, this)) current = null;
    super.dispose();
  }
}

class _ReaderRootObserver extends NavigatorObserver {
  _ReaderRootObserver(this.sessions);
  final ReaderSessions sessions;

  @override
  void didChangeTop(Route<dynamic> topRoute, Route<dynamic>? previousTopRoute) {
    sessions._topChanged(topRoute);
  }
}

/// All existing entry points use this API. Standalone reader tests and other
/// consumers can still construct Reader directly without a workspace.
Future<void> openReader(Reader reader, {bool jump = false}) {
  final sessions = ReaderSessions.current;
  if (sessions == null) return App.rootContext.to(() => reader);
  sessions.add(
    ReaderSession(
      sourceKey: reader.type.sourceKey,
      id: reader.cid,
      title: reader.name,
      cover: reader.history.cover,
      ep: reader.initialChapter ?? 1,
      page: reader.initialPage ?? 1,
      group: reader.initialChapterGroup,
      props: ReaderProps(
        type: reader.type,
        cid: reader.cid,
        name: reader.name,
        chapters: reader.chapters,
        history: reader.history,
        author: reader.author,
        tags: reader.tags,
      ),
    ),
    jump: jump,
  );
  return sessions.show();
}

Future<void> openReaderWithLoading({
  required String id,
  required String sourceKey,
  String? title,
  String? cover,
  int? initialEp,
  int? initialPage,
  int? initialGroup,
}) {
  final sessions = ReaderSessions.current;
  if (sessions == null) {
    return App.rootContext.to(
      () => ReaderWithLoading(
        id: id,
        sourceKey: sourceKey,
        initialEp: initialEp,
        initialPage: initialPage,
        initialGroup: initialGroup,
      ),
    );
  }
  sessions.add(
    ReaderSession(
      sourceKey: sourceKey,
      id: id,
      title: title ?? id,
      cover: cover ?? '',
      ep: initialEp,
      page: initialPage,
      group: initialGroup,
    ),
    jump: initialEp != null || initialPage != null,
  );
  return sessions.show();
}

/// Mounted above the browsing navigator, but inside the app's window frame.
/// The reader navigator remains mounted when the transparent route is popped.
class ReaderWorkspaceHost extends StatelessWidget {
  const ReaderWorkspaceHost({
    super.key,
    required this.sessions,
    required this.child,
    this.enabled = true,
  });
  final ReaderSessions sessions;
  final Widget child;
  final bool enabled;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: sessions,
    builder: (context, _) {
      final show = enabled && sessions.visible;
      final backEdgeWidth = show && defaultTargetPlatform == TargetPlatform.iOS
          ? math.max(20.0, MediaQuery.viewPaddingOf(context).left)
          : 0.0;
      return _ReaderFloatingOverlay(
        sessions: sessions,
        backEdgeWidth: backEdgeWidth,
        show:
            enabled &&
            sessions.sessions.isNotEmpty &&
            sessions.preferences.showFloatingButton &&
            !sessions._switcherOpen &&
            (!sessions.preferences.floatingButtonOnlyInReader || show),
        child: Stack(
          fit: StackFit.expand,
          children: [
            ExcludeFocus(
              excluding: show,
              child: ExcludeSemantics(
                excluding: show,
                child: IgnorePointer(ignoring: show, child: child),
              ),
            ),
            if (sessions.sessions.isNotEmpty)
              Offstage(
                offstage: !show,
                child: TickerMode(
                  enabled: show,
                  child: ExcludeFocus(
                    excluding: !show,
                    child: HeroControllerScope.none(
                      child: Navigator(
                        key: sessions.navigatorKey,
                        onGenerateRoute: (_) => MaterialPageRoute<void>(
                          builder: (_) => _ReaderWorkspace(sessions: sessions),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            // The visible reader sits above the root Navigator, whose
            // transparent route only receives programmatic/system Back. Put
            // the iOS edge gesture on the reader surface, not that route.
            if (backEdgeWidth > 0)
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                width: backEdgeWidth,
                child: _ReaderBackSwipe(onBack: sessions.handleBack),
              ),
          ],
        ),
      );
    },
  );
}

class _ReaderBackSwipe extends StatelessWidget {
  const _ReaderBackSwipe({required this.onBack});

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) => RawGestureDetector(
    // No child: a translucent hit still lets the reader receive its taps and
    // vertical gestures. Only horizontal touch drags from this strip compete.
    behavior: HitTestBehavior.translucent,
    excludeFromSemantics: true,
    gestures: {
      _ReaderBackSwipeRecognizer:
          GestureRecognizerFactoryWithHandlers<_ReaderBackSwipeRecognizer>(
            _ReaderBackSwipeRecognizer.new,
            (recognizer) => recognizer.onBack = onBack,
          ),
    },
  );
}

class _ReaderBackSwipeRecognizer extends HorizontalDragGestureRecognizer {
  _ReaderBackSwipeRecognizer()
    : super(supportedDevices: const {PointerDeviceKind.touch}) {
    dragStartBehavior = DragStartBehavior.down;
    onStart = (details) => _start = details.globalPosition;
    onEnd = (details) {
      if (!_released) return;
      final delta = details.globalPosition - _start;
      final velocity = details.primaryVelocity ?? 0;
      if (delta.dx > delta.dy.abs() * 1.25 &&
          velocity > -500 &&
          (delta.dx >= 64 || (delta.dx >= 24 && velocity >= 500))) {
        onBack();
      }
    };
  }

  late VoidCallback onBack;
  Offset _start = Offset.zero;
  bool _released = false;

  @override
  void handleEvent(PointerEvent event) {
    // Flutter reports onEnd for both an accepted drag's up and cancel.
    // Navigation must only commit on a real release.
    _released = event is PointerUpEvent;
    super.handleEvent(event);
  }
}

/// The switcher stays independent of the reader's transient controls. Its
/// position is normalized within the safe area so rotation preserves docking.
class _ReaderFloatingOverlay extends StatefulWidget {
  const _ReaderFloatingOverlay({
    required this.sessions,
    required this.show,
    required this.backEdgeWidth,
    required this.child,
  });
  final ReaderSessions sessions;
  final bool show;
  final double backEdgeWidth;
  final Widget child;

  @override
  State<_ReaderFloatingOverlay> createState() => _ReaderFloatingOverlayState();
}

class _ReaderFloatingOverlayState extends State<_ReaderFloatingOverlay> {
  Offset? _dragPosition;

  @override
  void didUpdateWidget(covariant _ReaderFloatingOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.show) _dragPosition = null;
  }

  @override
  Widget build(BuildContext context) {
    final preferences = widget.sessions.preferences;
    final size = preferences.floatingButtonSize.toDouble();
    final media = MediaQuery.of(context);
    final padding = EdgeInsets.fromLTRB(
      math.max(media.padding.left, media.viewPadding.left),
      math.max(media.padding.top, media.viewPadding.top),
      math.max(media.padding.right, media.viewPadding.right),
      math.max(media.padding.bottom, media.viewPadding.bottom),
    );
    final gestures = media.systemGestureInsets;
    final colors = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final left =
            math.max(
              widget.backEdgeWidth,
              math.max(padding.left, gestures.left),
            ) +
            8;
        final right = math.max(
          left,
          constraints.maxWidth -
              size -
              math.max(padding.right, gestures.right) -
              8,
        );
        final top = padding.top + 8;
        final bottom = math.max(
          top,
          constraints.maxHeight -
              size -
              math.max(
                math.max(padding.bottom, gestures.bottom),
                media.viewInsets.bottom,
              ) -
              8,
        );
        final dock = Offset(
          preferences.floatingButtonRight ? right : left,
          top + (bottom - top) * preferences.floatingButtonFraction,
        );
        final position = _dragPosition ?? dock;
        final clamped = Offset(
          position.dx.clamp(left, right).toDouble(),
          position.dy.clamp(top, bottom).toDouble(),
        );
        return Stack(
          fit: StackFit.expand,
          children: [
            widget.child,
            if (widget.show)
              AnimatedPositioned(
                duration: _dragPosition == null
                    ? const Duration(milliseconds: 180)
                    : Duration.zero,
                curve: Curves.easeOut,
                left: clamped.dx,
                top: clamped.dy,
                width: size,
                height: size,
                child: AnimatedOpacity(
                  duration: const Duration(milliseconds: 120),
                  opacity: _dragPosition == null
                      ? preferences.floatingButtonOpacity / 100
                      : 1,
                  child: Semantics(
                    label: 'Open comics'.tl,
                    button: true,
                    child: GestureDetector(
                      key: const Key('reader-floating-tab-button'),
                      onPanStart: (_) =>
                          setState(() => _dragPosition = clamped),
                      onPanUpdate: (details) => setState(() {
                        final next = (_dragPosition ?? clamped) + details.delta;
                        _dragPosition = Offset(
                          next.dx.clamp(left, right).toDouble(),
                          next.dy.clamp(top, bottom).toDouble(),
                        );
                      }),
                      onPanEnd: (_) {
                        final finalPosition = _dragPosition ?? clamped;
                        widget.sessions.setFloatingPosition(
                          right: finalPosition.dx >= (left + right) / 2,
                          fraction: bottom == top
                              ? 0
                              : (finalPosition.dy - top) / (bottom - top),
                        );
                        setState(() => _dragPosition = null);
                      },
                      onPanCancel: () => setState(() => _dragPosition = null),
                      child: Material(
                        color: colors.secondaryContainer,
                        elevation: 4,
                        shape: const CircleBorder(),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () =>
                              unawaited(widget.sessions.openSwitcher()),
                          child: Center(
                            child: Badge.count(
                              count: widget.sessions.sessions.length,
                              child: Icon(
                                Icons.tab,
                                color: colors.onSecondaryContainer,
                                size: size * .48,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _ReaderWorkspace extends StatefulWidget {
  const _ReaderWorkspace({required this.sessions});
  final ReaderSessions sessions;
  @override
  State<_ReaderWorkspace> createState() => _ReaderWorkspaceState();
}

class _ReaderWorkspaceState extends State<_ReaderWorkspace> {
  ReaderSessions get sessions => widget.sessions;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: sessions,
    builder: (context, _) {
      final show = TickerMode.valuesOf(context).enabled && sessions.visible;
      final preferences = sessions.preferences;
      final windowWidth = MediaQuery.sizeOf(context).width;
      final desktopSidebar = App.isDesktop && windowWidth >= 800;
      final showSidebar = desktopSidebar && sessions.sidebarOpen;
      final sidebarWidth = math.min(
        preferences.sidebarWidth.toDouble(),
        windowWidth - 400,
      );
      final list = sessions.sessions;
      final current = sessions.active == null
          ? -1
          : list.indexOf(sessions.active!);
      final content = list.isEmpty
          ? Center(
              child: TextButton(
                onPressed: sessions.browse,
                child: Text('Browse comics'.tl),
              ),
            )
          : IndexedStack(
              index: current < 0 ? 0 : current,
              children: [
                for (final session in list)
                  KeyedSubtree(
                    key: ValueKey(session.identity),
                    child: session.warm
                        ? TickerMode(
                            enabled:
                                show && identical(session, sessions.active),
                            child: ExcludeFocus(
                              excluding:
                                  !show || !identical(session, sessions.active),
                              child: _ReaderSessionView(
                                key: ValueKey(session.revision),
                                session: session,
                                sessions: sessions,
                                active:
                                    show && identical(session, sessions.active),
                                onTabs: () {
                                  if (desktopSidebar) {
                                    sessions.toggleSidebar();
                                  } else {
                                    unawaited(sessions.openSwitcher());
                                  }
                                },
                              ),
                            ),
                          )
                        : const SizedBox.expand(),
                  ),
              ],
            );
      return CallbackShortcuts(
        bindings: {
          if (preferences.keyboardShortcuts)
            const SingleActivator(LogicalKeyboardKey.tab, control: true): () =>
                sessions.next(),
          if (preferences.keyboardShortcuts)
            const SingleActivator(
              LogicalKeyboardKey.tab,
              control: true,
              shift: true,
            ): () =>
                sessions.next(reverse: true),
          if (preferences.keyboardShortcuts)
            const SingleActivator(LogicalKeyboardKey.keyW, control: true): () {
              final active = sessions.active;
              if (active != null) sessions.close(active);
            },
        },
        child: Material(
          child: Row(
            children: [
              if (showSidebar)
                SizedBox(
                  width: sidebarWidth,
                  child: _ReaderSessionList(sessions: sessions),
                ),
              if (showSidebar) const VerticalDivider(width: 1),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final media = MediaQuery.of(context);
                    return MediaQuery(
                      data: media.copyWith(size: constraints.biggest),
                      child: content,
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _ReaderSessionList extends StatelessWidget {
  const _ReaderSessionList({required this.sessions, this.modal = false});
  final ReaderSessions sessions;
  final bool modal;

  void _browse(BuildContext context) {
    if (modal) Navigator.of(context).pop();
    sessions.browse();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: sessions,
    builder: (context, _) => SafeArea(
      // SideBarRoute already reserves the bottom (including the keyboard)
      // and right safe insets. Only a docked desktop sidebar owns all insets.
      bottom: !modal,
      right: !modal,
      child: Column(
        children: [
          ListTile(
            leading: IconButton(
              icon: const Icon(Icons.arrow_back),
              tooltip: 'Browse comics'.tl,
              onPressed: () => _browse(context),
            ),
            title: Text('Open comics'.tl),
            trailing: modal
                ? IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  )
                : null,
          ),
          Expanded(
            child: ListView.builder(
              itemCount: sessions.sessions.length,
              itemBuilder: (context, index) {
                final s = sessions.sessions[index];
                return ListTile(
                  selected: identical(s, sessions.active),
                  selectedTileColor: Theme.of(
                    context,
                  ).colorScheme.secondaryContainer,
                  leading: !sessions.preferences.showCovers
                      ? null
                      : s.cover.isEmpty
                      ? const Icon(Icons.menu_book_outlined)
                      : SizedBox(width: 38, height: 54, child: altCover(s)),
                  title: Text(
                    s.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: sessions.preferences.showProgress
                      ? Text(
                          [
                            if (s.group != null)
                              'Group @group'.tlParams({'group': s.group!}),
                            if (s.ep != null)
                              'Chapter @ep'.tlParams({'ep': s.ep!}),
                            if (s.page != null)
                              'Page @page'.tlParams({'page': s.page!}),
                          ].join(' · '),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        )
                      : null,
                  trailing: IconButton(
                    icon: const Icon(Icons.close),
                    tooltip: 'Close tab'.tl,
                    onPressed: () {
                      if (modal && sessions.sessions.length == 1) {
                        Navigator.of(context).pop();
                      }
                      sessions.close(s);
                    },
                  ),
                  onTap: () {
                    if (modal) Navigator.of(context).pop();
                    sessions.select(s);
                    if (!sessions.visible) {
                      unawaited(sessions.show());
                    } else if (modal) {
                      sessions.navigatorKey.currentState?.popUntil(
                        (r) => r.isFirst,
                      );
                    }
                  },
                );
              },
            ),
          ),
          ListTile(
            leading: const Icon(Icons.settings_outlined),
            title: Text('Multi-comic reading'.tl),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.to(() => const ReaderWorkspaceSettings()),
          ),
          ListTile(
            leading: const Icon(Icons.add),
            title: Text('Browse comics'.tl),
            onTap: () => _browse(context),
          ),
        ],
      ),
    ),
  );

  Widget altCover(ReaderSession session) {
    String url = session.cover;
    if (session.sourceKey == 'local') {
      final local = LocalManager().find(session.id, ComicType.local);
      if (local == null) return const Icon(Icons.menu_book_outlined);
      url = 'file://${local.coverFile.path}';
    }
    return Image(
      image: CachedImageProvider(
        url,
        sourceKey: session.sourceKey,
        cid: session.id,
        fallbackToLocalCover: true,
      ),
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => const Icon(Icons.menu_book_outlined),
    );
  }
}

class _ReaderSessionView extends StatefulWidget {
  const _ReaderSessionView({
    super.key,
    required this.session,
    required this.sessions,
    required this.active,
    required this.onTabs,
  });
  final ReaderSession session;
  final ReaderSessions sessions;
  final bool active;
  final VoidCallback onTabs;
  @override
  State<_ReaderSessionView> createState() => _ReaderSessionViewState();
}

class _ReaderSessionViewState extends State<_ReaderSessionView> {
  String? error;
  bool loading = false;
  late final revision = widget.session.revision;

  Future<void> load() async {
    if (loading || widget.session.props != null || !widget.active) return;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final result = await loadReaderProps(
        widget.session.id,
        widget.session.sourceKey,
      );
      if (!mounted) return;
      if (result.error) {
        setState(() => error = result.errorMessage);
      } else {
        widget.sessions.loaded(widget.session, revision, result.data);
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  void initState() {
    super.initState();
    scheduleMicrotask(() {
      if (mounted) unawaited(load());
    });
  }

  @override
  void didUpdateWidget(covariant _ReaderSessionView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.active && widget.active && error == null) {
      scheduleMicrotask(() {
        if (mounted) unawaited(load());
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.session;
    final p = s.props;
    if (p == null) {
      return Scaffold(
        appBar: AppBar(
          leading: BackButton(onPressed: widget.sessions.browse),
          title: Text(s.title),
          actions: [
            IconButton(
              icon: const Icon(Icons.tab),
              tooltip: 'Open comics'.tl,
              onPressed: widget.onTabs,
            ),
          ],
        ),
        body: error == null
            ? const Center(child: CircularProgressIndicator())
            : NetworkError(message: error!, retry: load, withAppbar: false),
      );
    }
    return Reader(
      type: p.type,
      cid: p.cid,
      name: p.name,
      chapters: p.chapters,
      history: p.history,
      author: p.author,
      tags: p.tags,
      initialChapter: s.ep ?? p.history.ep,
      initialPage: s.page ?? p.history.page,
      initialChapterGroup: s.ep == null ? p.history.group : s.group,
      active: widget.active,
      session: s,
      onTabs: widget.onTabs,
      onProgress: (h) => widget.sessions.progress(s, revision, h),
    );
  }
}
