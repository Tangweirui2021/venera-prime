/// Device-local preferences for the multi-comic reading workspace.
///
/// A limit of zero means unlimited resident readers. Neither resource policy
/// ever closes a tab; a released reader can reopen at its recorded progress.
class ReaderWorkspacePreferences {
  const ReaderWorkspacePreferences({
    this.maxResidentReaders = 0,
    this.releaseIdleReaders = false,
    this.idleMinutes = 15,
    this.restoreTabs = true,
    this.sidebarOpenByDefault = true,
    this.sidebarWidth = 245,
    this.showCovers = true,
    this.showProgress = true,
    this.keyboardShortcuts = true,
    this.resumeAutoPageTurning = true,
    this.showFloatingButton = true,
    this.floatingButtonOnlyInReader = false,
    this.floatingButtonSize = 44,
    this.floatingButtonOpacity = 65,
    this.floatingButtonRight = false,
    this.floatingButtonFraction = 0.45,
  });

  static const settingKey = 'readerWorkspace';
  static const defaults = ReaderWorkspacePreferences();
  static const maxResidentLimit = 9999;
  static const maxIdleMinutes = 10080;
  static const minSidebarWidth = 180;
  static const maxSidebarWidth = 480;
  static const minFloatingButtonSize = 36;
  static const maxFloatingButtonSize = 72;
  static const minFloatingButtonOpacity = 20;

  final int maxResidentReaders;
  final bool releaseIdleReaders;
  final int idleMinutes;
  final bool restoreTabs;
  final bool sidebarOpenByDefault;
  final int sidebarWidth;
  final bool showCovers;
  final bool showProgress;
  final bool keyboardShortcuts;
  final bool resumeAutoPageTurning;
  final bool showFloatingButton;
  final bool floatingButtonOnlyInReader;
  final int floatingButtonSize;
  final int floatingButtonOpacity;
  final bool floatingButtonRight;
  final double floatingButtonFraction;

  factory ReaderWorkspacePreferences.fromStorage(Object? data) {
    if (data is! Map) return defaults;
    bool boolean(String key, bool fallback) {
      final value = data[key];
      return value is bool ? value : fallback;
    }

    int integer(String key, int fallback, int min, int max) {
      final value = data[key];
      return value is int && value >= min && value <= max ? value : fallback;
    }

    return ReaderWorkspacePreferences(
      maxResidentReaders: integer(
        'maxResidentReaders',
        defaults.maxResidentReaders,
        0,
        maxResidentLimit,
      ),
      releaseIdleReaders: boolean(
        'releaseIdleReaders',
        defaults.releaseIdleReaders,
      ),
      idleMinutes: integer(
        'idleMinutes',
        defaults.idleMinutes,
        1,
        maxIdleMinutes,
      ),
      restoreTabs: boolean('restoreTabs', defaults.restoreTabs),
      sidebarOpenByDefault: boolean(
        'sidebarOpenByDefault',
        defaults.sidebarOpenByDefault,
      ),
      sidebarWidth: integer(
        'sidebarWidth',
        defaults.sidebarWidth,
        minSidebarWidth,
        maxSidebarWidth,
      ),
      showCovers: boolean('showCovers', defaults.showCovers),
      showProgress: boolean('showProgress', defaults.showProgress),
      keyboardShortcuts: boolean(
        'keyboardShortcuts',
        defaults.keyboardShortcuts,
      ),
      resumeAutoPageTurning: boolean(
        'resumeAutoPageTurning',
        defaults.resumeAutoPageTurning,
      ),
      showFloatingButton: boolean(
        'showFloatingButton',
        defaults.showFloatingButton,
      ),
      floatingButtonOnlyInReader: boolean(
        'floatingButtonOnlyInReader',
        defaults.floatingButtonOnlyInReader,
      ),
      floatingButtonSize: integer(
        'floatingButtonSize',
        defaults.floatingButtonSize,
        minFloatingButtonSize,
        maxFloatingButtonSize,
      ),
      floatingButtonOpacity: integer(
        'floatingButtonOpacity',
        defaults.floatingButtonOpacity,
        minFloatingButtonOpacity,
        100,
      ),
      floatingButtonRight: boolean(
        'floatingButtonRight',
        defaults.floatingButtonRight,
      ),
      floatingButtonFraction: switch (data['floatingButtonFraction']) {
        final num value when value.isFinite && value >= 0 && value <= 1 =>
          value.toDouble(),
        _ => defaults.floatingButtonFraction,
      },
    );
  }

  Map<String, dynamic> toJson() => {
    'maxResidentReaders': maxResidentReaders,
    'releaseIdleReaders': releaseIdleReaders,
    'idleMinutes': idleMinutes,
    'restoreTabs': restoreTabs,
    'sidebarOpenByDefault': sidebarOpenByDefault,
    'sidebarWidth': sidebarWidth,
    'showCovers': showCovers,
    'showProgress': showProgress,
    'keyboardShortcuts': keyboardShortcuts,
    'resumeAutoPageTurning': resumeAutoPageTurning,
    'showFloatingButton': showFloatingButton,
    'floatingButtonOnlyInReader': floatingButtonOnlyInReader,
    'floatingButtonSize': floatingButtonSize,
    'floatingButtonOpacity': floatingButtonOpacity,
    'floatingButtonRight': floatingButtonRight,
    'floatingButtonFraction': floatingButtonFraction,
  };

  ReaderWorkspacePreferences copyWith({
    int? maxResidentReaders,
    bool? releaseIdleReaders,
    int? idleMinutes,
    bool? restoreTabs,
    bool? sidebarOpenByDefault,
    int? sidebarWidth,
    bool? showCovers,
    bool? showProgress,
    bool? keyboardShortcuts,
    bool? resumeAutoPageTurning,
    bool? showFloatingButton,
    bool? floatingButtonOnlyInReader,
    int? floatingButtonSize,
    int? floatingButtonOpacity,
    bool? floatingButtonRight,
    double? floatingButtonFraction,
  }) => ReaderWorkspacePreferences(
    maxResidentReaders: maxResidentReaders ?? this.maxResidentReaders,
    releaseIdleReaders: releaseIdleReaders ?? this.releaseIdleReaders,
    idleMinutes: idleMinutes ?? this.idleMinutes,
    restoreTabs: restoreTabs ?? this.restoreTabs,
    sidebarOpenByDefault: sidebarOpenByDefault ?? this.sidebarOpenByDefault,
    sidebarWidth: sidebarWidth ?? this.sidebarWidth,
    showCovers: showCovers ?? this.showCovers,
    showProgress: showProgress ?? this.showProgress,
    keyboardShortcuts: keyboardShortcuts ?? this.keyboardShortcuts,
    resumeAutoPageTurning: resumeAutoPageTurning ?? this.resumeAutoPageTurning,
    showFloatingButton: showFloatingButton ?? this.showFloatingButton,
    floatingButtonOnlyInReader:
        floatingButtonOnlyInReader ?? this.floatingButtonOnlyInReader,
    floatingButtonSize: floatingButtonSize ?? this.floatingButtonSize,
    floatingButtonOpacity: floatingButtonOpacity ?? this.floatingButtonOpacity,
    floatingButtonRight: floatingButtonRight ?? this.floatingButtonRight,
    floatingButtonFraction:
        floatingButtonFraction ?? this.floatingButtonFraction,
  );

  Object get _identity => (
    maxResidentReaders,
    releaseIdleReaders,
    idleMinutes,
    restoreTabs,
    sidebarOpenByDefault,
    sidebarWidth,
    showCovers,
    showProgress,
    keyboardShortcuts,
    resumeAutoPageTurning,
    showFloatingButton,
    floatingButtonOnlyInReader,
    floatingButtonSize,
    floatingButtonOpacity,
    floatingButtonRight,
    floatingButtonFraction,
  );

  @override
  bool operator ==(Object other) =>
      other is ReaderWorkspacePreferences && _identity == other._identity;

  @override
  int get hashCode => _identity.hashCode;
}
