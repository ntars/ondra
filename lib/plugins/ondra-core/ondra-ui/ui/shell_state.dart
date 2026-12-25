import 'package:material_ui/material_ui.dart' hide Text;

import '../../../../design/form_factor.dart';

/// 一级导航与桌面模块 ID 分开，历史 ID「status」实际代表聊天。
enum AndroidTab {
  chat('聊天'),
  status('状态'),
  plugins('插件'),
  settings('设置');

  const AndroidTab(this.label);
  final String label;
}

/// 从设置首页进入的分组。搜索结果直接打开目标页，不插入中间分组。
enum AndroidSettingsSection {
  data('数据与备份'),
  help('帮助与反馈');

  const AndroidSettingsSection(this.title);
  final String title;
}

/// 设置搜索和主题选择器使用同一组名称。
extension ShellThemeLabel on ThemeMode {
  String get settingLabel => switch (this) {
    ThemeMode.light => '浅色',
    ThemeMode.dark => '深色',
    ThemeMode.system => '跟随系统',
  };
}

/// 壳层状态：当前页、两栏开合、沉浸式对话、登录态、设置开关。
///
/// 没有引入状态管理库——骨架阶段这些状态只被外壳与页面读，用
/// [ChangeNotifier] + [InheritedNotifier] 足够，且不留第三方依赖。
///
/// 明暗模式放在这里，是因为它有了**运行期开关**：设置里可选浅色 / 深色 /
/// 跟随系统（默认后者）。选择结果由 [onThemeModeChanged] 交给上层落盘，
/// 这个类不认识文件系统。
class ShellState extends ChangeNotifier {
  ShellState({
    required String initialId,
    this._themeMode = ThemeMode.system,
    this.onThemeModeChanged,
    bool initialSidebarOpen = true,
  }) : _activeId = initialId,
       _sidebarOpen = initialSidebarOpen;

  final ValueChanged<ThemeMode>? onThemeModeChanged;

  String _activeId;
  bool _sidebarOpen;
  bool _railOpen = true;
  bool _chatFocus = false;
  bool _settingsOpen = false;
  bool _timelineOpen = false;
  ThemeMode _themeMode;

  /// 功能详情盖在当前一级页面上，返回后仍停在进入它的分区。
  bool _mobilePageOpen = false;
  AndroidTab _androidTab = AndroidTab.chat;
  AndroidTab get androidTab => _androidTab;

  // 设置的页面栈独立保留，聊天历史和记忆星图不能覆盖正在看的日志或表单。
  String? _settingsModule;
  String? get settingsModule => _settingsModule;
  AndroidSettingsSection? _settingsSection;
  AndroidSettingsSection? get settingsSection => _settingsSection;
  set settingsSection(AndroidSettingsSection? value) {
    if (_settingsSection == value) return;
    _settingsSection = value;
    notifyListeners();
  }

  AndroidTab? _returnFromSettings;
  bool _searchingSettings = false;
  bool get searchingSettings => _searchingSettings;
  set searchingSettings(bool value) {
    if (_searchingSettings == value) return;
    _searchingSettings = value;
    notifyListeners();
  }

  void selectAndroidTab(AndroidTab tab) {
    if (tab == _androidTab) {
      if (tab == AndroidTab.settings) {
        settingsPane = null;
        _settingsModule = null;
        _settingsSection = null;
        _searchingSettings = false;
        _timelineOpen = false;
      } else if (!_mobilePageOpen) {
        return;
      }
    }
    _returnFromSettings = null;
    _androidTab = tab;
    _mobilePageOpen = false;
    notifyListeners();
  }

  String get activeId => _androidTab == AndroidTab.settings
      ? _settingsModule ?? _activeId
      : _activeId;

  ThemeMode get themeMode => _themeMode;

  set themeMode(ThemeMode value) {
    if (value == _themeMode) return;
    _themeMode = value;
    onThemeModeChanged?.call(value);
    notifyListeners();
  }

  bool get sidebarOpen => _sidebarOpen;
  bool get railOpen => _railOpen;

  /// 沉浸式对话：左栏收起、右栏铺满整张纸片。
  ///
  /// 它不是第三个「栏的开合」，而是「这一屏在做什么」：平时三栏并置是为了
  /// 扫视，沉浸是为了长对话——只有一个主题、一条时间线，不该被导航和页面
  /// 各切走三分之一。所以它同时约束两件事，必须由一个状态表达，
  /// 否则会出现「左栏收了但右栏还是 280」这种中间态。
  bool get chatFocus => _chatFocus;

  bool get settingsOpen => ondraIsAndroid
      ? _androidTab == AndroidTab.settings && settingsPane != null
      : _settingsOpen;

  /// 打开设置面板时落在哪一栏。由入口（如侧栏账户行 → 人设）指定，
  /// 面板取走后清空：下一次从菜单进，还是落回通用。
  ShellPane? settingsPane;

  /// 手机上是否正盖着功能详情页。
  ///
  /// 见 [_mobilePageOpen] 的说明。桌面布局不读它，恒为 false。
  bool get mobilePageOpen => _androidTab == AndroidTab.settings
      ? _settingsModule != null
      : _mobilePageOpen;

  /// 时间线：把整个窗口接管过去。
  ///
  /// 它和「设置面板」一样是覆盖层，但比设置更彻底——设置是浮在页面上的一个
  /// 面板，时间线是把三栏一起吞掉换成一个空间。所以它不进 `Navigator`：
  /// 退出时应当回到原来那一页、那一栏的开合状态，而不是「返回上一页」。
  bool get timelineOpen => _timelineOpen;

  set activeId(String value) {
    if (value == _activeId) return;
    _activeId = value;
    notifyListeners();
  }

  set mobilePageOpen(bool value) {
    if (value == _mobilePageOpen) return;
    _mobilePageOpen = value;
    notifyListeners();
  }

  /// 手机上从抽屉里选了某一项：切页、盖住聊天、收起抽屉，三个动作一次做完。
  ///
  /// 为什么合成一个方法：分三次赋值会触发三次通知，中间那两帧里
  /// 「页面已经切了但聊天还盖在上面」会被画出来，肉眼看到抽屉消失的瞬间
  /// 底下闪一下聊天。
  /// [chatId] 是例外：聊天页本身就是手机的主界面，选它等于「回到聊天」，
  /// 不是「盖一张聊天上去」。真盖上去会得到两层聊天——下面那层还活着、
  /// 上面这层是新的实例，草稿与滚动位置都对不上。
  void openMobilePage(String id, {String? chatId}) {
    if (_androidTab == AndroidTab.settings) {
      _settingsModule = id;
      settingsPane = null;
      notifyListeners();
      return;
    }
    _activeId = id;
    _mobilePageOpen = id != chatId;
    _sidebarOpen = false;
    notifyListeners();
  }

  /// 手机上从功能页返回其上一级。
  void closeMobilePage() {
    if (!mobilePageOpen) return;
    if (_androidTab == AndroidTab.settings) {
      _settingsModule = null;
    } else {
      _mobilePageOpen = false;
    }
    notifyListeners();
  }

  set sidebarOpen(bool value) {
    if (value == _sidebarOpen) return;
    _sidebarOpen = value;
    notifyListeners();
  }

  set railOpen(bool value) {
    if (value == _railOpen) return;
    _railOpen = value;
    // 右栏都收了，就没有「沉浸」可言了，顺手退掉，免得下次开右栏时
    // 左栏凭空不见。
    if (!value) _chatFocus = false;
    notifyListeners();
  }

  set chatFocus(bool value) {
    if (value == _chatFocus) return;
    _chatFocus = value;
    // 进沉浸必须有右栏：它是这一屏的主体。
    if (value) _railOpen = true;
    notifyListeners();
  }

  set settingsOpen(bool value) {
    if (ondraIsAndroid) {
      if (value) {
        if (_androidTab != AndroidTab.settings) {
          // 首次引导和聊天页的模型入口，系统返回仍回到来源页。
          _returnFromSettings = _androidTab;
          _androidTab = AndroidTab.settings;
          _settingsSection = null;
          _searchingSettings = false;
          _timelineOpen = false;
        }
        _settingsModule = null;
        settingsPane ??= ShellPane.general;
      } else {
        settingsPane = null;
        _androidTab = _returnFromSettings ?? _androidTab;
        _returnFromSettings = null;
      }
      notifyListeners();
      return;
    }
    if (value == _settingsOpen) return;
    _settingsOpen = value;
    notifyListeners();
  }

  set timelineOpen(bool value) {
    if (value == _timelineOpen) return;
    _timelineOpen = value;
    // 两个覆盖层不叠着：进来时把设置关掉，退出时不会莫名其妙弹出一个设置面板。
    if (value) _settingsOpen = false;
    notifyListeners();
  }

  void toggleSidebar() => sidebarOpen = !_sidebarOpen;
  void toggleRail() => railOpen = !_railOpen;
  void toggleChatFocus() => chatFocus = !_chatFocus;
}

/// 向下传递 [ShellState] 的作用域。
class ShellScope extends InheritedNotifier<ShellState> {
  const ShellScope({super.key, required ShellState state, required super.child})
    : super(notifier: state);

  static ShellState of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<ShellScope>();
    assert(scope != null, 'ShellScope 未挂载：页面必须位于 OndraShell 之内');
    return scope!.notifier!;
  }
}

/// 设置入口与详情页共用名称。桌面和 iOS 只列出原有的四个大类。
enum ShellPane {
  general('通用设置', androidTitle: '外观与语言'),
  modelApi('模型连接'),
  persona('人设设定', androidTitle: '人设管理'),
  about('关于空谷'),
  conversation('对话偏好'),
  memory('记忆'),
  voice('语音'),
  notifications('通知'),
  privacy('隐私与安全'),
  storage('存储管理'),
  feedback('问题反馈');

  const ShellPane(this.label, {String? androidTitle})
    : androidTitle = androidTitle ?? label;

  final String label;
  final String androidTitle;
}
