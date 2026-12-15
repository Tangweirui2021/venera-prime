import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/window_frame.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/chapter_trim.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/favorites.dart';
import 'package:venera/foundation/history.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/foundation/reader_workspace_preferences.dart';
import 'package:venera/pages/reader/reader.dart';
import 'package:venera/pages/settings/reader_workspace.dart';
import 'package:venera/pages/settings/settings_page.dart';
import 'package:venera/utils/translations.dart';

ReaderSession entry(String id, {String source = 'local', int? page}) =>
    ReaderSession(sourceKey: source, id: id, title: id, page: page);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppTranslation.init);

  test(
    'sessions are source-scoped, deduplicated and persist in order',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'reader-session-test-',
      );
      final file = File('${root.path}/sessions.json');
      final sessions = ReaderSessions(
        storage: file,
        preferences: const ReaderWorkspacePreferences(maxResidentReaders: 2),
      );
      final first = sessions.add(entry('same', page: 5));
      final other = sessions.add(entry('same', source: 'another', page: 12));
      expect(sessions.sessions, [first, other]);
      expect(sessions.add(entry('same', page: 1)), same(first));
      expect(first.page, 5);
      // Deliberate links still jump to the requested chapter/page.
      sessions.add(entry('same', page: 7), jump: true);
      expect(first.page, 7);
      expect(first.revision, 1);
      final third = sessions.add(entry('third'));
      expect(sessions.sessions.where((s) => s.warm).length, 2);
      expect(third.warm, isTrue);
      sessions.close(third);
      expect(sessions.active, same(other));
      sessions.select(first);
      await sessions.flush();
      sessions.dispose();

      final restored = ReaderSessions(storage: file);
      await restored.restore();
      expect(restored.sessions.map((s) => s.identity), [
        first.identity,
        other.identity,
      ]);
      expect(restored.active?.identity, first.identity);
      expect(restored.active?.page, 7);
      expect(restored.sessions.every((s) => !s.warm), isTrue);
      restored.dispose();
      await root.delete(recursive: true);
    },
  );

  test(
    'malformed session records do not prevent valid tabs from restoring',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'reader-session-invalid-',
      );
      final file = File('${root.path}/sessions.json');
      final valid = entry('valid', page: 8);
      await file.writeAsString(
        jsonEncode({
          'sessions': [
            null,
            {},
            {'source': 123, 'id': 'bad'},
            valid.toJson(),
            valid.toJson(),
          ],
          'active': 'not present',
        }),
      );
      final sessions = ReaderSessions(storage: file);
      await sessions.restore();
      expect(sessions.sessions.single.id, 'valid');
      expect(sessions.active?.page, 8);
      sessions.dispose();
      await root.delete(recursive: true);
    },
  );

  test('idle warm tabs release their reader while retaining progress', () {
    final sessions = ReaderSessions(
      preferences: const ReaderWorkspacePreferences(releaseIdleReaders: true),
    );
    final a = sessions.add(entry('idle', page: 9));
    final b = sessions.add(entry('active', page: 3));
    a.lastActive = DateTime.now().subtract(const Duration(minutes: 16));
    sessions.select(b);
    expect(a.warm, isFalse);
    expect(a.page, 9);
    sessions.next(reverse: true);
    expect(sessions.active, same(a));
    expect(a.warm, isTrue);
    sessions.dispose();
  });

  test(
    'defaults retain all readers and changing the limit never closes tabs',
    () {
      final sessions = ReaderSessions(
        preferences: ReaderWorkspacePreferences.defaults,
      );
      final entries = [
        for (var i = 0; i < 8; i++)
          sessions.add(entry('comic-$i', page: i + 1)),
      ];
      entries.first.lastActive = DateTime.now().subtract(
        const Duration(days: 1),
      );
      sessions.select(entries.last);
      expect(sessions.sessions.length, 8);
      expect(sessions.sessions.every((s) => s.warm), isTrue);

      sessions.updatePreferences(
        sessions.preferences.copyWith(maxResidentReaders: 2),
      );
      expect(sessions.sessions.length, 8);
      expect(sessions.sessions.where((s) => s.warm).length, 2);
      expect(entries.last.warm, isTrue);
      expect(entries.first.warm, isFalse);
      expect(entries.first.page, 1);

      sessions.updatePreferences(
        sessions.preferences.copyWith(maxResidentReaders: 0),
      );
      sessions.select(entries.first);
      expect(entries.first.warm, isTrue);
      expect(sessions.sessions.where((s) => s.warm).length, 3);
      expect(sessions.sessions.length, 8);
      sessions.dispose();
    },
  );

  test('idle release switch and duration take effect immediately', () {
    final sessions = ReaderSessions(
      preferences: ReaderWorkspacePreferences.defaults,
    );
    final a = sessions.add(entry('a', page: 9));
    final b = sessions.add(entry('b'));
    a.lastActive = DateTime.now().subtract(const Duration(minutes: 4));
    sessions.updatePreferences(
      sessions.preferences.copyWith(releaseIdleReaders: true, idleMinutes: 5),
    );
    expect(a.warm, isTrue);
    sessions.updatePreferences(sessions.preferences.copyWith(idleMinutes: 3));
    expect(a.warm, isFalse);
    expect(a.page, 9);
    expect(b.warm, isTrue);
    expect(sessions.sessions, [a, b]);

    sessions.updatePreferences(
      sessions.preferences.copyWith(releaseIdleReaders: false),
    );
    sessions.select(a);
    sessions.select(b);
    a.lastActive = DateTime.now().subtract(const Duration(days: 1));
    sessions.select(b);
    expect(a.warm, isTrue);
    sessions.dispose();
  });

  testWidgets(
    'idle release timer fires at the deadline and is canceled when disabled',
    (tester) async {
      var now = DateTime(2026, 1, 1);
      final sessions = ReaderSessions(
        clock: () => now,
        preferences: const ReaderWorkspacePreferences(
          releaseIdleReaders: true,
          idleMinutes: 2,
        ),
      );
      try {
        final a = sessions.add(entry('a', page: 11));
        now = now.add(const Duration(minutes: 1));
        await tester.pump(const Duration(minutes: 1));
        final b = sessions.add(entry('b'));
        expect(a.warm, isTrue);
        now = now.add(const Duration(minutes: 2));
        await tester.pump(const Duration(minutes: 2));
        expect(a.warm, isFalse);
        expect(b.warm, isFalse);
        expect(a.page, 11);
        expect(sessions.sessions.length, 2);
        sessions.select(a);
        sessions.updatePreferences(
          sessions.preferences.copyWith(releaseIdleReaders: false),
        );
        now = now.add(const Duration(days: 1));
        await tester.pump(const Duration(days: 1));
        expect(a.warm, isTrue);
      } finally {
        sessions.dispose();
      }
    },
  );

  test(
    'disable restart restoration without closing the current comics',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'reader-persistence-toggle-',
      );
      final file = File('${root.path}/sessions.json');
      final sessions = ReaderSessions(
        storage: file,
        preferences: ReaderWorkspacePreferences.defaults,
      );
      try {
        final a = sessions.add(entry('a', page: 12));
        final b = sessions.add(entry('b', page: 7));
        await sessions.flush();
        expect(
          (jsonDecode(await file.readAsString())['sessions'] as List).length,
          2,
        );
        sessions.updatePreferences(
          sessions.preferences.copyWith(restoreTabs: false),
        );
        await sessions.flush();
        expect(sessions.sessions, [a, b]);
        expect(jsonDecode(await file.readAsString())['sessions'], isEmpty);
        final reopened = ReaderSessions(
          storage: file,
          preferences: sessions.preferences,
        );
        await reopened.restore();
        expect(reopened.sessions, isEmpty);
        reopened.dispose();

        sessions.updatePreferences(
          sessions.preferences.copyWith(restoreTabs: true),
        );
        await sessions.flush();
        final restored = ReaderSessions(
          storage: file,
          preferences: sessions.preferences,
        );
        await restored.restore();
        expect(restored.sessions.map((s) => s.page), [12, 7]);
        expect(restored.active?.id, 'b');
        restored.dispose();
      } finally {
        sessions.dispose();
        await root.delete(recursive: true);
      }
    },
  );

  test(
    'workspace device settings normalize invalid data and remain local on sync',
    () {
      final old = appdata.settings.readerWorkspace;
      final sessions = ReaderSessions();
      try {
        final custom = old.copyWith(
          maxResidentReaders: 20,
          releaseIdleReaders: true,
          idleMinutes: 90,
          sidebarWidth: 320,
          sidebarOpenByDefault: false,
          showCovers: false,
          showProgress: false,
          keyboardShortcuts: false,
          restoreTabs: false,
          resumeAutoPageTurning: false,
          showFloatingButton: false,
          floatingButtonOnlyInReader: true,
          floatingButtonSize: 60,
          floatingButtonOpacity: 90,
          floatingButtonRight: true,
          floatingButtonFraction: 0.8,
        );
        appdata.settings.readerWorkspace = custom;
        expect(sessions.preferences, custom);
        expect(sessions.sidebarOpen, isFalse);
        sessions.toggleSidebar();
        expect(sessions.sidebarOpen, isTrue);
        expect(ReaderWorkspacePreferences.fromStorage(custom.toJson()), custom);
        final normalized = ReaderWorkspacePreferences.fromStorage({
          'maxResidentReaders': -1,
          'idleMinutes': 'invalid',
          'sidebarWidth': 100000,
          'restoreTabs': 'invalid',
          'showCovers': false,
          'floatingButtonSize': 1000,
          'floatingButtonOpacity': -1,
          'floatingButtonFraction': 1.5,
        });
        expect(normalized.maxResidentReaders, 0);
        expect(normalized.idleMinutes, 15);
        expect(normalized.sidebarWidth, 245);
        expect(normalized.restoreTabs, isTrue);
        expect(normalized.showCovers, isFalse);
        expect(normalized.showFloatingButton, isTrue);
        expect(normalized.floatingButtonSize, 44);
        expect(normalized.floatingButtonOpacity, 65);
        expect(normalized.floatingButtonFraction, 0.45);
        appdata.syncData({
          'settings': {
            ReaderWorkspacePreferences.settingKey: ReaderWorkspacePreferences
                .defaults
                .toJson(),
          },
        }, persist: false);
        expect(appdata.settings.readerWorkspace, custom);
      } finally {
        sessions.dispose();
        appdata.settings.readerWorkspace = old;
      }
    },
  );

  testWidgets('floating comic button docks, resizes and hides independently', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final sessions = ReaderSessions(
      preferences: const ReaderWorkspacePreferences(),
    );
    sessions.add(entry('a'));
    sessions.add(entry('b'));
    try {
      await tester.pumpWidget(
        MaterialApp(
          builder: (_, child) =>
              ReaderWorkspaceHost(sessions: sessions, child: child!),
          home: const Scaffold(body: Text('Library')),
        ),
      );
      await tester.pumpAndSettle();
      final button = find.byKey(const Key('reader-floating-tab-button'));
      final original = tester.getRect(button);
      expect(original.left, lessThan(20));
      expect(original.width, 44);
      await tester.drag(button, const Offset(350, 250));
      await tester.pumpAndSettle();
      expect(sessions.preferences.floatingButtonRight, isTrue);
      expect(sessions.preferences.floatingButtonFraction, greaterThan(.5));
      expect(tester.getRect(button).right, greaterThan(380));
      sessions.updatePreferences(
        sessions.preferences.copyWith(
          floatingButtonSize: 60,
          floatingButtonOpacity: 80,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.getRect(button).width, 60);
      expect(sessions.preferences.floatingButtonOpacity, 80);
      tester.view.physicalSize = const Size(800, 400);
      await tester.pumpAndSettle();
      expect(tester.getRect(button).right, greaterThan(780));
      expect(tester.getRect(button).bottom, lessThan(400));
      sessions.updatePreferences(
        sessions.preferences.copyWith(showFloatingButton: false),
      );
      await tester.pumpAndSettle();
      expect(button, findsNothing);
      expect(sessions.sessions.length, 2);
      sessions.updatePreferences(
        sessions.preferences.copyWith(showFloatingButton: true),
      );
      await tester.pumpAndSettle();
      expect(button, findsOneWidget);
      sessions.close(sessions.sessions.last);
      sessions.close(sessions.sessions.single);
      await tester.pumpAndSettle();
      expect(button, findsNothing);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      sessions.dispose();
    }
  });

  testWidgets('switcher footer reserves bottom safe inset exactly once', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 47, bottom: 34);
    tester.view.viewPadding = const FakeViewPadding(top: 47, bottom: 34);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewPadding);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final sessions = ReaderSessions(
      preferences: const ReaderWorkspacePreferences(showCovers: false),
    );
    sessions.add(entry('a'));
    sessions.add(entry('b'));
    try {
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: App.rootNavigatorKey,
          navigatorObservers: [sessions.observer],
          builder: (_, child) =>
              ReaderWorkspaceHost(sessions: sessions, child: child!),
          home: const Scaffold(body: Text('Library')),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('reader-floating-tab-button')));
      await tester.pumpAndSettle();
      final browse = find.widgetWithText(ListTile, 'Browse comics');
      final settings = find.widgetWithText(ListTile, 'Multi-comic reading');
      expect(tester.getRect(browse).bottom, closeTo(844 - 34, 1));
      expect(
        tester.getRect(settings).bottom,
        closeTo(tester.getRect(browse).top, 1),
      );
      // On a device without a bottom safe area, the final row is flush.
      tester.view.padding = const FakeViewPadding(top: 47);
      tester.view.viewPadding = const FakeViewPadding(top: 47);
      await tester.pumpAndSettle();
      expect(tester.getRect(browse).bottom, closeTo(844, 1));
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      sessions.dispose();
    }
  });

  testWidgets('readers remain mounted across tabs and library navigation', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final root = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('reader-workspace-'),
    ))!;
    App.dataPath = root.path;
    App.cachePath = root.path;
    for (final channel in [
      'flutter_memory_info',
      'window_manager',
      'venera/method_channel',
    ]) {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        MethodChannel(channel),
        (call) async => call.method == 'isMaximized' ? false : null,
      );
    }
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => root.path,
    );
    appdata.settings['readerMode'] = 'galleryLeftToRight';
    appdata.settings['enablePageAnimation'] = false;
    appdata.settings['enableTapToTurnPages'] = true;
    appdata.settings['enableDoubleTapToZoom'] = false;
    appdata.settings['enableClockAndBatteryInfoInReader'] = false;
    appdata.settings['enableTurnPageByVolumeKey'] = false;
    appdata.settings['recordReadingStatistics'] = false;
    appdata.settings['removeReadLaterOnComplete'] = false;
    appdata.settings['webdav'] = [];
    final List<LocalComic> comics = [];
    await tester.runAsync(() async {
      Directory('${root.path}/local').createSync(recursive: true);
      File('${root.path}/local_path').writeAsStringSync('${root.path}/local');
      await LocalManager().init();
      await LocalFavoritesManager().init();
      await HistoryManager().init();
      // Use an actual engine-encoded image rather than a hard-coded PNG
      // fixture that may have invalid chunk checksums on stricter codecs.
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawRect(
        const Rect.fromLTWH(0, 0, 240, 360),
        Paint()..color = Colors.blueGrey,
      );
      final picture = recorder.endRecording();
      final image = await picture.toImage(240, 360);
      final encoded = await image.toByteData(format: ui.ImageByteFormat.png);
      final bytes = encoded!.buffer.asUint8List();
      image.dispose();
      picture.dispose();
      for (final id in ['comic-a', 'comic-b']) {
        final dir = Directory('${root.path}/local/$id')
          ..createSync(recursive: true);
        for (var i = 1; i <= 5; i++) {
          File('${dir.path}/$i.png').writeAsBytesSync(bytes);
        }
        final comic = LocalComic(
          id: id,
          title: id,
          subtitle: '',
          tags: [],
          directory: id,
          chapters: null,
          cover: '1.png',
          comicType: ComicType.local,
          downloadedChapters: [],
          createdAt: DateTime.now(),
        );
        await LocalManager().add(comic);
        comics.add(comic);
      }
    });
    final sessions = ReaderSessions();
    ReaderSessions.current = sessions;
    App.readerBackHandler = sessions.handleBack;
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: App.rootNavigatorKey,
        navigatorObservers: [sessions.observer],
        builder: (_, child) =>
            WindowFrame(ReaderWorkspaceHost(sessions: sessions, child: child!)),
        home: const Scaffold(body: Center(child: Text('Library'))),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 75)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Reader reader(LocalComic comic) => Reader(
      type: comic.comicType,
      cid: comic.id,
      name: comic.title,
      chapters: comic.chapters,
      history: History.fromModel(model: comic, ep: 1, page: 1),
      author: '',
      tags: [],
    );
    Finder byId(String id) => find.byWidgetPredicate(
      (w) => w is Reader && w.cid == id,
      skipOffstage: false,
    );
    try {
      unawaited(openReader(reader(comics[0])));
      await settle();
      expect(sessions.visible, isTrue);
      final dynamic a = tester.state(byId('comic-a'));
      expect(a.isLoading, isFalse);
      expect(a.toPage(3, animate: false), isTrue);
      await settle();
      expect(sessions.active?.page, 3);
      // Tap zones are relative to the reader pane, not the full window.
      final pane = tester.getRect(byId('comic-a'));
      await tester.tapAt(Offset(pane.left + 20, pane.center.dy));
      await settle();
      expect(a.page, 2);
      await tester.tapAt(Offset(pane.right - 20, pane.center.dy));
      await settle();
      expect(a.page, 3);
      // Auto page turning must stop cleanly at the last image without
      // retaining a cancelled timer that prevents starting again.
      final oldInterval = appdata.settings['autoPageTurningInterval'];
      appdata.settings['autoPageTurningInterval'] = 1;
      expect(a.toPage(5, animate: false), isTrue);
      await settle();
      a.autoPageTurning(comics[0].id, ComicType.local);
      await tester.pump(const Duration(milliseconds: 1100));
      expect(a.autoPageTurningTimer, isNull);
      expect(a.page, 5);
      expect(a.toPage(3, animate: false), isTrue);
      appdata.settings['autoPageTurningInterval'] = oldInterval;
      await settle();
      // An unrelated root route (e.g. authentication or a comic link) must
      // cover the workspace without destroying its live views.
      unawaited(
        App.rootNavigatorKey.currentState!.push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('Root panel')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(sessions.visible, isFalse);
      expect(find.text('Root panel'), findsOneWidget);
      App.rootNavigatorKey.currentState!.pop();
      await tester.pumpAndSettle();
      expect(sessions.visible, isTrue);
      expect(tester.state(byId('comic-a')), same(a));
      expect(await App.rootNavigatorKey.currentState!.maybePop(), isTrue);
      await settle();
      expect(sessions.visible, isFalse);
      expect(HistoryManager().find(comics[0].id, ComicType.local)?.page, 3);
      expect(find.byType(Reader), findsNothing);
      expect(tester.state(byId('comic-a')), same(a));
      unawaited(openReader(reader(comics[1])));
      await settle();
      final dynamic b = tester.state(byId('comic-b'));
      expect(b.isLoading, isFalse);
      expect(a.isActive, isFalse);
      expect(a.turnPage(forward: true), isFalse);
      expect(b.toPage(2, animate: false), isTrue);
      await settle();
      b.autoPageTurning(comics[1].id, ComicType.local);
      expect(b.autoPageTurningTimer, isNotNull);
      await tester.tap(find.widgetWithText(ListTile, 'comic-a').first);
      await settle();
      expect(tester.state(byId('comic-a')), same(a));
      expect(a.page, 3);
      expect(b.page, 2);
      expect(b.isActive, isFalse);
      expect(b.autoPageTurningTimer, isNull);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await settle();
      expect(sessions.active?.id, 'comic-b');
      expect(b.autoPageTurningTimer, isNotNull);
      sessions.select(sessions.sessions.first);
      await settle();
      final settingsTile = find.widgetWithText(ListTile, 'Multi-comic reading');
      await tester.tap(settingsTile);
      await tester.pumpAndSettle();
      expect(find.byType(ReaderWorkspaceSettings), findsOneWidget);
      sessions.navigatorKey.currentState!.pop();
      await settle();
      final originalPreferences = appdata.settings.readerWorkspace;
      appdata.settings.readerWorkspace = originalPreferences.copyWith(
        resumeAutoPageTurning: false,
        sidebarWidth: 320,
        showCovers: false,
        showProgress: false,
        keyboardShortcuts: false,
      );
      await settle();
      final tile = tester.widget<ListTile>(
        find.widgetWithText(ListTile, 'comic-b'),
      );
      expect(tile.leading, isNull);
      expect(tile.subtitle, isNull);
      expect(tester.getRect(byId('comic-a')).left, greaterThan(pane.left));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await settle();
      expect(sessions.active?.id, 'comic-a');
      sessions.select(sessions.sessions.last);
      await settle();
      expect(b.autoPageTurningTimer, isNull);
      appdata.settings.readerWorkspace = originalPreferences.copyWith(
        sidebarOpenByDefault: false,
      );
      await settle();
      expect(find.widgetWithText(ListTile, 'comic-a'), findsNothing);
      expect(tester.state(byId('comic-b')), same(b));
      appdata.settings.readerWorkspace = originalPreferences;
      await settle();
      expect(find.widgetWithText(ListTile, 'comic-a'), findsOneWidget);
      sessions.select(sessions.sessions.first);
      await settle();
      // Narrow screens reuse the Reader toolbar's modal comic switcher.
      tester.view.physicalSize = const Size(600, 800);
      await settle();
      await tester.tapAt(tester.getRect(byId('comic-a')).center);
      await settle();
      final switcher = find.descendant(
        of: byId('comic-a'),
        matching: find.byIcon(Icons.tab, skipOffstage: false),
      );
      await tester.tap(switcher);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, 'comic-b'));
      await settle();
      expect(sessions.active?.id, 'comic-b');
      expect(b.page, 2);
      // The global reader mode must also update a mounted, inactive comic.
      appdata.settings['readerMode'] = 'galleryRightToLeft';
      await settle();
      expect(a.mode, ReaderMode.galleryRightToLeft);
      expect(b.mode, ReaderMode.galleryRightToLeft);
      expect(a.page, 3);
      expect(b.page, 2);
      appdata.settings.setEnabledComicSpecificSettings(
        'comic-a',
        'local',
        true,
      );
      appdata.settings.setReaderSetting(
        'comic-a',
        'local',
        'readerMode',
        'galleryLeftToRight',
      );
      appdata.settings['readerMode'] = 'continuousTopToBottom';
      await settle();
      expect(a.mode, ReaderMode.galleryLeftToRight);
      expect(b.mode, ReaderMode.continuousTopToBottom);
      expect(tester.state(byId('comic-a')), same(a));
      expect(tester.state(byId('comic-b')), same(b));
      appdata.settings.resetComicReaderSettings('comic-a@local');
      await settle();
      expect(a.mode, ReaderMode.continuousTopToBottom);
      appdata.settings['readerMode'] = 'galleryLeftToRight';
      await settle();
      expect(a.mode, ReaderMode.galleryLeftToRight);
      expect(b.mode, ReaderMode.galleryLeftToRight);
      // The floating switcher works without displaying the reader toolbar.
      final floating = find.byKey(const Key('reader-floating-tab-button'));
      expect(floating, findsOneWidget);
      await tester.tap(floating);
      await tester.pumpAndSettle();
      expect(floating, findsNothing);
      await tester.tap(find.widgetWithText(ListTile, 'comic-a'));
      await settle();
      expect(sessions.active?.id, 'comic-a');
      sessions.browse();
      await settle();
      expect(sessions.visible, isFalse);
      expect(floating, findsOneWidget);
      // The primary settings entry is under App, not just the Reading menu.
      unawaited(
        App.rootNavigatorKey.currentState!.push(
          MaterialPageRoute<void>(
            builder: (_) => const Material(child: AppSettings()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(SwitchListTile, 'Show floating comic button'),
        findsOneWidget,
      );
      await tester.tap(
        find.widgetWithText(ListTile, 'Multi-comic reading settings'),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ReaderWorkspaceSettings), findsOneWidget);
      App.rootNavigatorKey.currentState!.pop();
      await tester.pumpAndSettle();
      App.rootNavigatorKey.currentState!.pop();
      await tester.pumpAndSettle();
      appdata.settings.readerWorkspace = originalPreferences.copyWith(
        floatingButtonOnlyInReader: true,
      );
      await settle();
      expect(floating, findsNothing);
      appdata.settings.readerWorkspace = originalPreferences.copyWith(
        showFloatingButton: false,
      );
      await settle();
      expect(floating, findsNothing);
      appdata.settings.readerWorkspace = originalPreferences;
      await settle();
      await tester.tap(floating);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, 'comic-b'));
      await settle();
      expect(sessions.visible, isTrue);
      expect(sessions.active?.id, 'comic-b');
      expect(tester.state(byId('comic-a')), same(a));
      expect(tester.state(byId('comic-b')), same(b));
      sessions.select(sessions.sessions.first);
      await settle();
      tester.view.physicalSize = const Size(1200, 800);
      await settle();
      // Back closes a reader-local modal before leaving the workspace.
      final nav = sessions.navigatorKey.currentState!;
      unawaited(
        nav.push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('Panel')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(await App.rootNavigatorKey.currentState!.maybePop(), isTrue);
      await tester.pumpAndSettle();
      expect(sessions.visible, isTrue);
      expect(nav.canPop(), isFalse);

      // Exercise iOS edge Back through the real gallery, including the
      // reader-local switcher. The transparent root route must not close
      // a comic tab or replace the mounted reader when going to the library.
      tester.view.physicalSize = const Size(390, 844);
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        sessions.select(sessions.active!); // Rebuild the host with iOS enabled.
        await settle();
        expect(tester.getRect(floating).left, greaterThanOrEqualTo(20));
        const edge = Offset(15, 260);
        const swipe = Offset(160, 0);
        await tester.timedDragFrom(
          const Offset(120, 260),
          const Offset(240, 0),
          const Duration(milliseconds: 300),
        );
        await settle();
        expect(sessions.visible, isTrue);
        expect(a.page, 2);
        expect(a.toPage(3, animate: false), isTrue);
        await settle();

        final cancelled = await tester.startGesture(edge);
        await cancelled.moveBy(swipe);
        await cancelled.cancel();
        await settle();
        expect(sessions.visible, isTrue);

        await tester.dragFrom(edge, const Offset(12, 0));
        await tester.dragFrom(edge, const Offset(0, 120));
        await tester.dragFrom(edge, const Offset(90, 120));
        await settle();
        expect(sessions.visible, isTrue);

        await tester.tap(floating);
        await tester.pumpAndSettle();
        expect(nav.canPop(), isTrue);
        await tester.dragFrom(edge, swipe);
        await tester.pumpAndSettle();
        expect(nav.canPop(), isFalse);
        expect(sessions.visible, isTrue);

        await tester.dragFrom(edge, swipe);
        await settle();
        expect(sessions.visible, isFalse);
        expect(sessions.sessions.length, 2);
        expect(sessions.active?.page, 3);
        expect(tester.state(byId('comic-a')), same(a));
        unawaited(sessions.show());
        await settle();
        expect(sessions.visible, isTrue);
        expect(tester.state(byId('comic-a')), same(a));
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }

      // The upstream crop setting changes only the matching live reader;
      // the persisted page is still the original, untrimmed image number.
      final oldTrims = appdata.settings['comicPageSkips'];
      try {
        appdata.settings['comicPageSkips'] = {
          ChapterTrim.key(comics[0].comicType.sourceKey, comics[0].id): [1, 1],
        };
        await settle();
        expect(a.images.length, 3);
        expect(a.page, 2);
        expect(sessions.active?.page, 3);
        expect(b.images.length, 5);
        expect(b.page, 2);
        expect(tester.state(byId('comic-a')), same(a));
        expect(tester.state(byId('comic-b')), same(b));
      } finally {
        appdata.settings['comicPageSkips'] = oldTrims;
      }
      await settle();
      expect(a.images.length, 5);
      expect(a.page, 3);

      sessions.close(sessions.sessions.last);
      await settle();
      expect(byId('comic-b'), findsNothing);
      expect(a.page, 3);
      expect(tester.takeException(), isNull);
      sessions.close(sessions.sessions.single);
      await settle();
      expect(sessions.visible, isFalse);
      expect(find.byType(Reader, skipOffstage: false), findsNothing);
    } finally {
      await tester.pumpWidget(const SizedBox());
      await settle();
      sessions.dispose();
      App.readerBackHandler = null;
      LocalManager().close();
      LocalFavoritesManager().close();
      HistoryManager().close();
      await tester.runAsync(() => root.delete(recursive: true));
    }
  });
}
