import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/window_frame.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/favorites.dart';
import 'package:venera/foundation/history.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/pages/reader/reader.dart';
import 'package:venera/utils/translations.dart';

ReaderSession entry(String id, {String source = 'local', int? page}) =>
    ReaderSession(sourceKey: source, id: id, title: id, page: page);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'sessions are source-scoped, deduplicated and persist in order',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'reader-session-test-',
      );
      final file = File('${root.path}/sessions.json');
      final sessions = ReaderSessions(storage: file, maxWarm: 2);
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

  testWidgets('readers remain mounted across tabs and library navigation', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await AppTranslation.init();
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
      final bytes = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVQIHWP4z8DwHwAFgAI/ScLttAAAAABJRU5ErkJggg==',
      );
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
      sessions.browse();
      await settle();
      expect(sessions.visible, isFalse);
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
      sessions.select(sessions.sessions.first);
      await settle();
      expect(tester.state(byId('comic-a')), same(a));
      expect(a.page, 3);
      expect(b.page, 2);
      expect(b.isActive, isFalse);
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
      expect(sessions.handleBack(), isTrue);
      await tester.pumpAndSettle();
      expect(sessions.visible, isTrue);
      expect(nav.canPop(), isFalse);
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
