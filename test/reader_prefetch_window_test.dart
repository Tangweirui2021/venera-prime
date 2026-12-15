import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:venera/utils/reader_prefetch_window.dart';

void main() {
  test(
    'prefetch is bounded, drops stale queued pages, and pauses by owner',
    () async {
      final started = <int>[];
      final cancelled = <int>[];
      final streams = <int, StreamController<void>>{};
      final prefetch = ReaderPrefetchWindow<int>((page) {
        started.add(page);
        return (streams[page] = StreamController<void>(
          onCancel: () => cancelled.add(page),
        )).stream;
      });

      prefetch.update([2, 3, 4, 5]);
      expect(started, [2, 3]);
      await streams[2]!.close();
      expect(started, [2, 3, 4]);
      prefetch.update([2, 4, 6, 7]);
      await streams[3]!.close();
      expect(started, [2, 3, 4, 6]);

      prefetch.pause();
      expect(cancelled, [2, 3, 4, 6]);
      expect(started, isNot(contains(7)));
      prefetch.update([4, 5]);
      expect(started, [2, 3, 4, 6, 4, 5]);
      prefetch.pause();
      for (final stream in streams.values) {
        unawaited(stream.close());
      }
    },
  );
}
