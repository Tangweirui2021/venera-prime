import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/reader_workspace_preferences.dart';
import 'package:venera/utils/translations.dart';

/// Workspace preferences apply to all open comics on this device, not to the
/// comic-specific reader settings of the comic currently being displayed.
class ReaderWorkspaceSettings extends StatelessWidget {
  const ReaderWorkspaceSettings({super.key, this.persist});
  final Future<void> Function()? persist;

  void _save(
    ReaderWorkspacePreferences Function(ReaderWorkspacePreferences) update,
  ) {
    appdata.settings.readerWorkspace = update(appdata.settings.readerWorkspace);
    unawaited(persist?.call() ?? appdata.saveData(false));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: appdata.settings,
    builder: (context, _) {
      final preferences = appdata.settings.readerWorkspace;
      return Material(
        child: SmoothCustomScrollView(
          slivers: [
            SliverAppbar(title: Text('Multi-comic reading'.tl)),
            SliverList.list(
              children: [
                _section(context, 'Floating comic button'.tl),
                SwitchListTile(
                  title: Text('Show floating comic button'.tl),
                  subtitle: Text(
                    'Drag to move it; tap to switch open comics.'.tl,
                  ),
                  value: preferences.showFloatingButton,
                  onChanged: (value) =>
                      _save((p) => p.copyWith(showFloatingButton: value)),
                ),
                SwitchListTile(
                  title: Text('Only show while reading'.tl),
                  subtitle: Text(
                    'Otherwise the button is also available when browsing comics.'
                        .tl,
                  ),
                  value: preferences.floatingButtonOnlyInReader,
                  onChanged: preferences.showFloatingButton
                      ? (value) => _save(
                          (p) => p.copyWith(floatingButtonOnlyInReader: value),
                        )
                      : null,
                ),
                _NumberPreference(
                  title: 'Floating button size (px)'.tl,
                  subtitle: 'Size of the circular comic switcher.'.tl,
                  value: preferences.floatingButtonSize,
                  displayValue: preferences.floatingButtonSize.toString(),
                  min: ReaderWorkspacePreferences.minFloatingButtonSize,
                  max: ReaderWorkspacePreferences.maxFloatingButtonSize,
                  enabled: preferences.showFloatingButton,
                  onChanged: (value) =>
                      _save((p) => p.copyWith(floatingButtonSize: value)),
                ),
                _NumberPreference(
                  title: 'Floating button opacity (%)'.tl,
                  subtitle: 'Opacity when not dragging the button.'.tl,
                  value: preferences.floatingButtonOpacity,
                  displayValue: '${preferences.floatingButtonOpacity}%',
                  min: ReaderWorkspacePreferences.minFloatingButtonOpacity,
                  max: 100,
                  enabled: preferences.showFloatingButton,
                  onChanged: (value) =>
                      _save((p) => p.copyWith(floatingButtonOpacity: value)),
                ),
                ListTile(
                  enabled: preferences.showFloatingButton,
                  leading: const Icon(Icons.restart_alt),
                  title: Text('Reset floating button position'.tl),
                  onTap: preferences.showFloatingButton
                      ? () => _save(
                          (p) => p.copyWith(
                            floatingButtonRight: ReaderWorkspacePreferences
                                .defaults
                                .floatingButtonRight,
                            floatingButtonFraction: ReaderWorkspacePreferences
                                .defaults
                                .floatingButtonFraction,
                          ),
                        )
                      : null,
                ),
                const Divider(),
                _section(context, 'Reader memory'.tl),
                _NumberPreference(
                  title: 'Maximum resident readers'.tl,
                  subtitle:
                      '0 means unlimited. Retained readers keep exact scroll and zoom positions; more readers use more memory.'
                          .tl,
                  value: preferences.maxResidentReaders,
                  displayValue: preferences.maxResidentReaders == 0
                      ? 'Unlimited'.tl
                      : preferences.maxResidentReaders.toString(),
                  min: 0,
                  max: ReaderWorkspacePreferences.maxResidentLimit,
                  onChanged: (value) =>
                      _save((p) => p.copyWith(maxResidentReaders: value)),
                ),
                SwitchListTile(
                  title: Text('Automatically release idle readers'.tl),
                  subtitle: Text(
                    'Only frees an inactive reading view. The comic stays open with its progress preserved.'
                        .tl,
                  ),
                  value: preferences.releaseIdleReaders,
                  onChanged: (value) =>
                      _save((p) => p.copyWith(releaseIdleReaders: value)),
                ),
                _NumberPreference(
                  title: 'Idle release time (minutes)'.tl,
                  subtitle:
                      'Release an inactive reader after this many minutes without use.'
                          .tl,
                  value: preferences.idleMinutes,
                  displayValue: preferences.idleMinutes.toString(),
                  min: 1,
                  max: ReaderWorkspacePreferences.maxIdleMinutes,
                  enabled: preferences.releaseIdleReaders,
                  onChanged: (value) =>
                      _save((p) => p.copyWith(idleMinutes: value)),
                ),
                const Divider(),
                _section(context, 'Session behavior'.tl),
                SwitchListTile(
                  title: Text('Restore open comics after restarting'.tl),
                  subtitle: Text(
                    'Keep the open comic list and chapter/page progress. Does not affect normal reading history.'
                        .tl,
                  ),
                  value: preferences.restoreTabs,
                  onChanged: (value) =>
                      _save((p) => p.copyWith(restoreTabs: value)),
                ),
                SwitchListTile(
                  title: Text('Resume auto page turning when returning'.tl),
                  subtitle: Text(
                    'Auto page turning is always paused in inactive tabs.'.tl,
                  ),
                  value: preferences.resumeAutoPageTurning,
                  onChanged: (value) =>
                      _save((p) => p.copyWith(resumeAutoPageTurning: value)),
                ),
                SwitchListTile(
                  title: Text('Comic tab keyboard shortcuts'.tl),
                  subtitle: const Text('Ctrl+Tab / Ctrl+Shift+Tab / Ctrl+W'),
                  value: preferences.keyboardShortcuts,
                  onChanged: (value) =>
                      _save((p) => p.copyWith(keyboardShortcuts: value)),
                ),
                const Divider(),
                _section(context, 'Open comics display'.tl),
                SwitchListTile(
                  title: Text('Show comic covers'.tl),
                  value: preferences.showCovers,
                  onChanged: (value) =>
                      _save((p) => p.copyWith(showCovers: value)),
                ),
                SwitchListTile(
                  title: Text('Show reading progress'.tl),
                  value: preferences.showProgress,
                  onChanged: (value) =>
                      _save((p) => p.copyWith(showProgress: value)),
                ),
                if (App.isDesktop) ...[
                  SwitchListTile(
                    title: Text('Show desktop sidebar by default'.tl),
                    subtitle: Text(
                      'The sidebar can still be toggled in the reader toolbar.'
                          .tl,
                    ),
                    value: preferences.sidebarOpenByDefault,
                    onChanged: (value) =>
                        _save((p) => p.copyWith(sidebarOpenByDefault: value)),
                  ),
                  _NumberPreference(
                    title: 'Desktop sidebar width (px)'.tl,
                    subtitle:
                        'Narrow windows may use a smaller sidebar to leave room for the reader.'
                            .tl,
                    value: preferences.sidebarWidth,
                    displayValue: preferences.sidebarWidth.toString(),
                    min: ReaderWorkspacePreferences.minSidebarWidth,
                    max: ReaderWorkspacePreferences.maxSidebarWidth,
                    onChanged: (value) =>
                        _save((p) => p.copyWith(sidebarWidth: value)),
                  ),
                ],
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.restart_alt),
                  title: Text('Reset multi-comic settings'.tl),
                  onTap: () =>
                      _save((_) => ReaderWorkspacePreferences.defaults),
                ),
                SizedBox(height: MediaQuery.of(context).padding.bottom + 16),
              ],
            ),
          ],
        ),
      );
    },
  );

  static Widget _section(BuildContext context, String title) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
    child: Text(
      title,
      style: Theme.of(context).textTheme.titleSmall?.copyWith(
        color: Theme.of(context).colorScheme.primary,
      ),
    ),
  );
}

class _NumberPreference extends StatelessWidget {
  const _NumberPreference({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.displayValue,
    required this.min,
    required this.max,
    required this.onChanged,
    this.enabled = true,
  });

  final String title;
  final String subtitle;
  final int value;
  final String displayValue;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;
  final bool enabled;

  Future<void> _edit(BuildContext context) async {
    final form = GlobalKey<FormState>();
    var next = value;
    final selected = await showDialog<int>(
      context: context,
      builder: (dialogContext) {
        void submit() {
          if (form.currentState?.validate() != true) return;
          form.currentState!.save();
          Navigator.of(dialogContext).pop(next);
        }

        return AlertDialog(
          title: Text(title),
          content: Form(
            key: form,
            child: TextFormField(
              initialValue: value.toString(),
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(
                helperText: '@min–@max'.tlParams({'min': min, 'max': max}),
              ),
              validator: (text) {
                final parsed = int.tryParse(text ?? '');
                if (parsed == null || parsed < min || parsed > max) {
                  return 'Enter a value from @min to @max'.tlParams({
                    'min': min,
                    'max': max,
                  });
                }
                return null;
              },
              onSaved: (text) => next = int.parse(text!),
              onFieldSubmitted: (_) => submit(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text('Cancel'.tl),
            ),
            FilledButton(onPressed: submit, child: Text('OK'.tl)),
          ],
        );
      },
    );
    if (selected != null && context.mounted) onChanged(selected);
  }

  @override
  Widget build(BuildContext context) => ListTile(
    enabled: enabled,
    title: Text(title),
    subtitle: Text(subtitle),
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(displayValue),
        const SizedBox(width: 8),
        const Icon(Icons.edit_outlined, size: 18),
      ],
    ),
    onTap: enabled ? () => _edit(context) : null,
  );
}
