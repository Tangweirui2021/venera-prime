import 'dart:async';

/// Disk-only prefetch for a rolling window around the visible reader page.
/// Visible image loads do not use this queue and never wait for it.
class ReaderPrefetchWindow<T extends Object> {
  ReaderPrefetchWindow(this._load);

  final Stream<void> Function(T) _load;
  static const _parallel = 2;
  final _running = <T, StreamSubscription<void>>{};
  final _completed = <T>{};
  var _wanted = <T>{};

  void update(Iterable<T> pages) {
    final wanted = pages.toSet();
    if (_wanted.length == wanted.length && _wanted.containsAll(wanted)) return;
    _completed.retainAll(wanted);
    _wanted = wanted;
    _pump();
  }

  void _pump() {
    for (final page in _wanted) {
      if (_running.length >= _parallel) break;
      if (_running.containsKey(page) || _completed.contains(page)) continue;
      // Treat a failed speculative load as attempted in this window. The
      // visible image provider handles retries when the reader reaches it.
      _running[page] = _load(page).listen(
        (_) {},
        onError: (Object _) {},
        onDone: () {
          _running.remove(page);
          if (_wanted.contains(page)) _completed.add(page);
          _pump();
        },
      );
    }
  }

  void pause() {
    _wanted.clear();
    _completed.clear();
    for (final subscription in _running.values) {
      unawaited(subscription.cancel());
    }
    _running.clear();
  }
}
