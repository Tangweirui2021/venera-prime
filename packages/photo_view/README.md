# Photo View (local dependency)

Imported from [venera-app/photo_view](https://github.com/venera-app/photo_view)
at `a1255d1b5945aad4b7323303ec2ecdf0c90ffc4c` (0.14.0), under the
included MIT license. Only the Dart library is vendored. Venera's reader
uses this fork's gesture, fit and retry extensions.

The local changes stop the layout-only image-stream listener after the first
frame, respect TickerMode even during first load, and expose a first-frame
callback to schedule reader prefetch after the visible page has loaded.
Prefer going back to a pinned upstream dependency once equivalent fixes and
the callback are available. Run the app's reader and Photo View regression
tests when upgrading.
