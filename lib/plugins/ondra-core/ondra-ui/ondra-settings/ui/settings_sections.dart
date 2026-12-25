import '../../ui/shell_state.dart';

/// 设置行与手机搜索使用同一份分组，未在手机上展示的桌面选项不会被搜到。
extension SettingsFields on ShellPane {
  List<String> get settingKeys => switch (this) {
    ShellPane.general => const [
      'general.language',
      'general.fontFamily',
      'general.fontSize',
    ],
    ShellPane.conversation => const [
      'dialog.enterSend',
      'dialog.replyLength',
      'dialog.timeMode',
    ],
    ShellPane.memory => const [
      'dialog.remember',
      'dialog.citeMemory',
      'memory.assistedRecall',
      'dialog.inferPreference',
      'memory.retention',
      'memory.autoSummarize',
    ],
    ShellPane.voice => const [
      'voice.tts',
      'voice.timbre',
      'voice.rate',
      'voice.asrLanguage',
    ],
    ShellPane.notifications => const ['general.notify', 'general.notifySound'],
    ShellPane.privacy => const [
      'privacy.voiceCloud',
      'privacy.imageCloud',
      'privacy.screenRead',
      'privacy.redactLogs',
    ],
    ShellPane.about => const ['about.channel', 'about.developerMode'],
    _ => const [],
  };
}
