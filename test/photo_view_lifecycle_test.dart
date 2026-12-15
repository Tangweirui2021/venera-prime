import 'dart:convert';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photo_view/photo_view.dart';

final gif = base64Decode(
  'R0lGODlhAgACAIEAAP8AAAAAAAAAAAAAACH/C05FVFNDQVBFMi4wAwEAAAAh+QQACAAAACwAAAAAAgACAAAIBgABCAQQEAAh+QQBCAABACwAAAAAAgACAIEAAP8AAAAAAAAAAAAIBgABCAQQEAA7',
);

class Probe extends ImageProvider<Probe> {
  Probe({this.failFirst = false});
  final bool failFirst;
  int loads = 0;
  int frames = 0;
  int listeners = 0;

  @override
  Future<Probe> obtainKey(ImageConfiguration config) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(Probe key, ImageDecoderCallback decode) {
    loads++;
    return CountedStream(
      failFirst && loads == 1
          ? Future.error(StateError('decode failed'))
          : ui
                .instantiateImageCodec(gif)
                .then((codec) => CountedCodec(codec, this)),
      this,
    );
  }
}

class CountedStream extends MultiFrameImageStreamCompleter {
  CountedStream(Future<ui.Codec> codec, this.probe)
    : super(codec: codec, scale: 1);
  final Probe probe;
  final tracked = <ImageStreamListener>[];

  @override
  void addListener(ImageStreamListener listener) {
    tracked.add(listener);
    probe.listeners = tracked.length;
    super.addListener(listener);
  }

  @override
  void removeListener(ImageStreamListener listener) {
    tracked.remove(listener);
    probe.listeners = tracked.length;
    super.removeListener(listener);
  }
}

class CountedCodec implements ui.Codec {
  CountedCodec(this.inner, this.probe);
  final ui.Codec inner;
  final Probe probe;

  @override
  int get frameCount => inner.frameCount;
  @override
  int get repetitionCount => inner.repetitionCount;
  @override
  Future<ui.FrameInfo> getNextFrame() {
    probe.frames++;
    return inner.getNextFrame();
  }

  @override
  void dispose() => inner.dispose();
}

void main() {
  testWidgets(
    'PhotoView retries a failed image and signals only the first frame',
    (tester) async {
      final provider = Probe(failFirst: true);
      var ready = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: PhotoView(
            imageProvider: provider,
            onImageReady: () => ready++,
            errorBuilder: (_, __, ___, retry) =>
                TextButton(onPressed: retry, child: const Text('Retry')),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Retry'), findsOneWidget);
      expect(ready, 0);
      await tester.tap(find.text('Retry'));
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 8)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('Retry'), findsNothing);
      expect(provider.loads, 2);
      expect(provider.frames, greaterThan(2));
      expect(ready, 1);
    },
  );

  testWidgets('fixed PhotoView pauses hidden decode and resumes', (
    tester,
  ) async {
    for (final photoView in [false, true]) {
      final provider = Probe();
      Widget host(bool visible) => MaterialApp(
        home: Scaffold(
          body: IndexedStack(
            index: visible ? 0 : 1,
            children: [
              TickerMode(
                enabled: visible,
                child: photoView
                    ? PhotoView(imageProvider: provider)
                    : Image(image: provider),
              ),
              const SizedBox.expand(),
            ],
          ),
        ),
      );
      Future<void> advance(int frames) async {
        for (var i = 0; i < frames; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 8)),
          );
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      if (photoView) {
        // A gallery restored behind another tab does not start this image.
        await tester.pumpWidget(host(false));
        await advance(3);
        expect(provider.loads, 0);
      }
      await tester.pumpWidget(host(true));
      await advance(12);
      expect(provider.frames, greaterThan(2));
      await tester.pumpWidget(host(false));
      await advance(3);
      final before = provider.frames;
      await advance(12);
      final additional = provider.frames - before;
      expect(provider.listeners, 0);
      expect(additional, 0);
      await tester.pumpWidget(host(true));
      await advance(12);
      expect(provider.frames, greaterThan(before + 2));
      expect(provider.loads, 1);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    }
  });
}
