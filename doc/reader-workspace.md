# Multi-comic reading workspace

The reader now keeps a source-scoped list of open comics. Opening a comic from
its details, local library, favorites or image favorites opens or selects its
tab. Explicit chapter and image links reposition that tab instead of creating
a duplicate.

- On desktop, the left sidebar shows open comics with cover, chapter and page.
  The tab button in the reader toolbar collapses or reopens the sidebar.
- On phones and narrow windows, tap the center of the reader to reveal its
  toolbar, then tap the tab button to open the comic switcher.
- Use the back button or **Browse comics** to browse the library without
  closing the tabs. Use **Open comics** in the main navigation to return.
- The close icon removes a tab without deleting the comic or its history.
- Desktop keyboard shortcuts: **Ctrl+Tab**, **Ctrl+Shift+Tab** (switch tabs),
  and **Ctrl+W** (close the selected tab).
- By default, all opened readers remain mounted and idle release is disabled.
  If desired, set a resident-reader limit or enable timed idle release in
  **Settings → Reading → Multi-comic reading** (also accessible from the comic
  switcher). Released views reopen at their recorded chapter and image page.
  Neither policy closes a tab.
- The app saves the open list, selected tab and chapter/page in its own
  app-data file, `reader_sessions.json`, separate from synchronized favorites
  and history. After restarting the app, choose **Open comics** to resume.
  Closing a tab does not remove its normal reading history. Restart
  restoration can be turned off without closing the currently open tabs.

Only the visible reader handles volume/keyboard input and automatic page
turning or starts new preloads. Switching pauses its reading statistics;
closing or changing chapters only cancels the relevant comic's image requests.

## Workspace settings

All options are device-local and apply immediately:

| Setting | Default |
| --- | --- |
| Maximum resident readers | Unlimited (0) |
| Automatically release idle readers | Off |
| Idle release time | 15 minutes (only used when enabled) |
| Restore open comics after restarting | On |
| Resume auto page turning when returning | On |
| Comic tab keyboard shortcuts | On |
| Show comic covers / reading progress | On / On |
| Show desktop sidebar by default | On |
| Desktop sidebar width | 245 px |

Keeping many reader views resident increases memory use. Enable either
resource policy if necessary on lower-memory devices; open comics and their
progress remain available. The settings page also provides a reset action.

## Validation

The branch's **Reader workspace validation** Actions workflow runs static
analysis and the complete Flutter test suite with built Linux native libraries.
It separately compiles and packages an unsigned iOS IPA for sideload signing;
it does not publish a release or change the app version.

The reader workspace tests cover session identity, ordering, restoration,
deduplication, warm-reader eviction, state retention, background tab
deactivation, local navigation and modal back handling. The image downloader
regression test verifies that canceling one comic does not affect another.
