import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/cache_manager.dart';
import 'package:venera/network/images.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('canceling one comic leaves another comic image request intact', () async {
    final root = await Directory.systemTemp.createTemp('prime-image-tabs-');
    App.dataPath = root.path;
    App.cachePath = root.path;
    CacheManager.instance = null;
    appdata.settings['proxy'] = 'direct';
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final requests = <String, Completer<HttpRequest>>{
      '/a': Completer<HttpRequest>(),
      '/b': Completer<HttpRequest>(),
    };
    final subscription = server.listen((request) {
      requests[request.uri.path]!.complete(request);
    });
    final url = 'http://127.0.0.1:${server.port}';
    final bytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNgYAAAAAMAASsJTYQAAAAASUVORK5CYII=',
    );
    try {
      final a = ImageDownloader.loadComicImage(
        '$url/a',
        null,
        'comic-a',
        '1',
      ).toList();
      final b = ImageDownloader.loadComicImage(
        '$url/b',
        null,
        'comic-b',
        '1',
      ).toList();
      final pendingA = await requests['/a']!.future.timeout(
        const Duration(seconds: 10),
      );
      final pendingB = await requests['/b']!.future.timeout(
        const Duration(seconds: 10),
      );
      ImageDownloader.cancelComicLoadingImages(null, 'comic-a', eid: '1');
      expect(await a, isEmpty);
      pendingB.response.add(bytes);
      await pendingB.response.close();
      expect((await b).last.imageBytes, bytes);
      pendingA.response.add(bytes);
      await pendingA.response.close();
    } finally {
      ImageDownloader.cancelAllLoadingImages();
      await subscription.cancel();
      await server.close(force: true);
      CacheManager.instance = null;
      await root.delete(recursive: true);
    }
  });

  test('prefetch stop only cancels an image when nobody needs it', () async {
    final root = await Directory.systemTemp.createTemp('prime-prefetch-stop-');
    App.dataPath = root.path;
    App.cachePath = root.path;
    CacheManager.instance = null;
    appdata.settings['proxy'] = 'direct';
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final held = Completer<HttpRequest>();
    final abandoned = Completer<HttpRequest>();
    final image = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNgYAAAAAMAASsJTYQAAAAASUVORK5CYII=',
    );
    var sharedCount = 0;
    var abandonedCount = 0;
    final listener = server.listen((request) async {
      if (request.uri.path == '/shared') {
        if (++sharedCount == 1) {
          held.complete(request);
          return;
        }
      } else if (++abandonedCount == 1) {
        abandoned.complete(request);
        return;
      }
      request.response.add(image);
      await request.response.close();
    });
    final base = 'http://127.0.0.1:${server.port}';
    const timeout = Duration(seconds: 10);
    try {
      final prefetch = ImageDownloader.prefetchComicImage(
        '$base/shared',
        null,
        'comic',
        'chapter',
      ).listen((_) {});
      final heldRequest = await held.future.timeout(timeout);
      final visible = ImageDownloader.loadComicImage(
        '$base/shared',
        null,
        'comic',
        'chapter',
      ).toList();
      await prefetch.cancel();
      heldRequest.response.add(image);
      await heldRequest.response.close();
      expect((await visible.timeout(timeout)).last.imageBytes, image);
      expect(sharedCount, 1);

      final unused = ImageDownloader.prefetchComicImage(
        '$base/unused',
        null,
        'comic',
        'chapter',
      ).listen((_) {});
      await abandoned.future.timeout(timeout);
      await unused.cancel();
      final reopened = await ImageDownloader.loadComicImage(
        '$base/unused',
        null,
        'comic',
        'chapter',
      ).toList().timeout(timeout);
      expect(reopened.last.imageBytes, image);
      expect(abandonedCount, 2);
    } finally {
      ImageDownloader.cancelAllLoadingImages();
      await listener.cancel();
      await server.close(force: true);
      final cache = CacheManager.instance;
      CacheManager.instance = null;
      await cache?.close();
      await root.delete(recursive: true);
    }
  });

  test('cache hit returns without attempting another network request', () async {
    final root = await Directory.systemTemp.createTemp('prime-image-download-');
    try {
      App.dataPath = root.path;
      App.cachePath = Directory('${root.path}/cache').path;
      CacheManager.instance = null;
      const url = 'http://127.0.0.1:1/must-not-be-requested.png';
      const cacheKey = '$url@null@comic@chapter';
      final imageBytes = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNgYAAAAAMAASsJTYQAAAAASUVORK5CYII=',
      );
      await CacheManager().writeCache(cacheKey, imageBytes);

      final events = await ImageDownloader.loadComicImageUnwrapped(
        url,
        null,
        'comic',
        'chapter',
      ).toList();

      expect(events, hasLength(1));
      expect(events.single.imageBytes, imageBytes);
    } finally {
      CacheManager.instance = null;
      await root.delete(recursive: true);
    }
  });
  test('refresh ignores a late response from the invalidated request', () async {
    final root = await Directory.systemTemp.createTemp('prime-image-refresh-');
    App.dataPath = root.path;
    App.cachePath = root.path;
    CacheManager.instance = null;
    appdata.settings['proxy'] = 'direct';
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final firstRequest = Completer<HttpRequest>();
    final image = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNgYAAAAAMAASsJTYQAAAAASUVORK5CYII=',
    );
    final fresh = [...image, 42];
    var requests = 0;
    final subscription = server.listen((request) async {
      if (++requests == 1) {
        firstRequest.complete(request);
      } else {
        request.response.add(fresh);
        await request.response.close();
      }
    });
    final url = 'http://127.0.0.1:${server.port}/page.png';
    try {
      final old = ImageDownloader.loadComicImage(url, null, 'c', 'e').toList();
      final pending = await firstRequest.future.timeout(
        const Duration(seconds: 10),
      );
      await ImageDownloader.invalidateComicImage(url, null, 'c', 'e');
      final events = await ImageDownloader.loadComicImage(
        url,
        null,
        'c',
        'e',
      ).toList();
      expect(events.last.imageBytes, fresh);
      pending.response.add(image);
      await pending.response.close();
      await old;
      await Future<void>.delayed(const Duration(milliseconds: 500));
      expect(await CacheManager().readCache('$url@null@c@e'), fresh);
      expect(requests, 2);
    } finally {
      ImageDownloader.cancelAllLoadingImages();
      await subscription.cancel();
      await server.close(force: true);
      CacheManager.instance = null;
      await root.delete(recursive: true);
    }
  });
}
