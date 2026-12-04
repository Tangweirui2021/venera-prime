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
  });

  static const settingKey = 'readerWorkspace';
  static const defaults = ReaderWorkspacePreferences();
  static const maxResidentLimit = 9999;
  static const maxIdleMinutes = 10080;
  static const minSidebarWidth = 180;
  static const maxSidebarWidth = 480;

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
  );

  @override
  bool operator ==(Object other) =>
      other is ReaderWorkspacePreferences && _identity == other._identity;

  @override
  int get hashCode => _identity.hashCode;
}
