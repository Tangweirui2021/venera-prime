import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/reader_workspace_preferences.dart';
import 'package:venera/pages/settings/reader_workspace.dart';
import 'package:venera/utils/translations.dart';

void main() {
  testWidgets('workspace settings validate and persist device-local options', (
    tester,
  ) async {
    await AppTranslation.init();
    final snapshot = Map<String, dynamic>.from(
      jsonDecode(jsonEncode(appdata.toJson())),
    );
    final root = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('reader-workspace-settings-'),
    ))!;
    App.dataPath = root.path;
    appdata.settings['language'] = 'en-US';
    appdata.settings.readerWorkspace = ReaderWorkspacePreferences.defaults;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Future<void> saveTap(Finder finder) async {
      await tester.runAsync(() async {
        await tester.tap(finder);
        await Future<void>.delayed(const Duration(milliseconds: 60));
        await appdata.saveData(false);
      });
      await tester.pumpAndSettle();
    }

    try {
      await tester.pumpWidget(
        const MaterialApp(home: ReaderWorkspaceSettings()),
      );
      final limitTile = find.widgetWithText(
        ListTile,
        'Maximum resident readers',
      );
      expect(find.text('Unlimited'), findsOneWidget);
      final idleTile = find.widgetWithText(
        ListTile,
        'Idle release time (minutes)',
      );
      expect(tester.widget<ListTile>(idleTile).enabled, isFalse);
      await tester.tap(limitTile);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), '10000');
      await tester.tap(find.widgetWithText(FilledButton, 'OK'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a value from 0 to 9999'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField), '12');
      await saveTap(find.widgetWithText(FilledButton, 'OK'));
      expect(appdata.settings.readerWorkspace.maxResidentReaders, 12);

      await saveTap(
        find.widgetWithText(
          SwitchListTile,
          'Automatically release idle readers',
        ),
      );
      expect(appdata.settings.readerWorkspace.releaseIdleReaders, isTrue);
      expect(tester.widget<ListTile>(idleTile).enabled, isTrue);
      await tester.tap(idleTile);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), '90');
      await saveTap(find.widgetWithText(FilledButton, 'OK'));
      expect(appdata.settings.readerWorkspace.idleMinutes, 90);

      final saved = jsonDecode(
        (await tester.runAsync(
          () => File('${root.path}/appdata.json').readAsString(),
        ))!,
      );
      final sync = jsonDecode(
        (await tester.runAsync(
          () => File('${root.path}/syncdata.json').readAsString(),
        ))!,
      );
      expect(
        ReaderWorkspacePreferences.fromStorage(
          saved['settings']['readerWorkspace'],
        ),
        appdata.settings.readerWorkspace,
      );
      expect(sync['settings']['readerWorkspace'], isNull);

      await tester.scrollUntilVisible(
        find.text('Reset multi-comic settings'),
        350,
      );
      await saveTap(
        find.widgetWithText(ListTile, 'Reset multi-comic settings'),
      );
      expect(
        appdata.settings.readerWorkspace,
        ReaderWorkspacePreferences.defaults,
      );
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() => appdata.saveData(false));
      appdata.restoreMemorySnapshot(snapshot);
      await tester.runAsync(() => root.delete(recursive: true));
    }
  });
}
