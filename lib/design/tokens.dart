import 'package:material_ui/material_ui.dart' hide Text;

import 'motion.dart';

/// 颜色令牌。
///
/// 分三层：**原始色**（这里）→ **角色名**（[OndraSkin] 里的 canvas / ink / line）
/// → **组件内联**。组件只允许引用角色名，不得直接写死色值。
///
/// 取值按界面明度层级固定：`black/white` 八级黑度、面层四个灰
/// （`#f6f6f6` 外壳 / `#ffffff` 内容 / `#fbfbfb` 右栏）。
///
/// **强调色是黑的，不是蓝的。** 空谷只有一种强调：由黑到灰的明度对比。
/// 名字沿用了 `accent`，是为了让调用点读起来仍然是「强调」这件事，
/// 而不是让每个页面都去直接写 `ink`——将来真要做单色主题切换，只改这里。
class OndraColor {
  const OndraColor._();

  /// 主强调色：选中、CTA、焦点环。取值等于正文色，靠字重与底色区分层级。
  static const accent = Color(0xFF1C1F28);
  static const accentHover = Color(0xFF000000);
  static const accentDeep = Color(0xFF111318);

  /// 强调底三个档：6% 选中、12% 按压、浅灰实底（留给强调块）。
  static const accentWash = Color(0x0F000000);
  static const accentWashStrong = Color(0x1F000000);
  static const accentSoft = Color(0xFFF0F0F0);
  static const accentSoftHover = Color(0xFFF6F6F6);
  static const accentRing = Color(0x33000000);

  static const danger = Color(0xFFFA382E);
  static const warning = Color(0xFFFF9F05);
  static const warningBg = Color(0x1AFF9F05);

  /// 文字梯度：基础正文 [ink]，其余按黑度分级。
  ///
  /// 原设计正文不是纯黑，是 `#1c1f28`（偏蓝的深灰）；二级 80%、三级 60%、
  /// 四级 40%、八级 30%、空态 20%。菜单文字用 80% 而非正文色。
  static const ink = Color(0xFF1C1F28);
  static const inkStrong = Color(0xFF333333);
  static const inkLogin = Color(0xFF191919);
  static const ink85 = Color(0xD9000000); // 85% 侧栏账号名
  static const ink80 = Color(0xCC000000);
  static const ink60 = Color(0x99000000);
  static const ink45 = Color(0x73000000);
  static const ink40 = Color(0x66000000);
  static const ink30 = Color(0x4D000000);
  static const ink25 = Color(0x40000000);
  static const ink24 = Color(0x3D000000);
  static const ink20 = Color(0x33000000);

  /// 线：1px 发丝线。这是本设计语言里替代投影的主要手段。
  ///
  /// **栏与栏之间的分割线用绝对色**（[divider]），不是半透明黑：同样的 5% 黑
  /// 叠在 `#f6f7fa` 与 `#fbfbfb` 上会得到两个值，同屏两条边界线一深一浅，
  /// 看起来就像一粗一细。绝对色与底色无关，两边永远同宽同深。
  ///
  /// 偏冷的浅灰，与玻璃侧栏的色相一致。
  static const divider = Color(0xFFE9EBF0);

  static const line = Color(0x1A000000); // 10% 标题栏下缘 / 分隔线
  static const lineCard = Color(0x14000000); // 8% 卡片描边 / 面板边框
  static const lineSoft = Color(0x0D000000); // 5% 侧栏右缘
  static const lineFaint = Color(0x0A000000); // 4% 列表行分隔

  /// 面：填充块（分组卡、标签底、hover）。
  static const fill = Color(0x0F000000); // 6% 三级面 / 分段选中
  static const fillHover = Color(0x0A000000); // 4% 菜单 hover
  static const fillSelected = Color(0x14000000); // 8% 菜单按压
  static const fillFaint = Color(0x0A000000); // 4% 设备卡底

  /// 面层四灰 + 白。
  static const surface = Color(0xFFFFFFFF);
  static const page = Color(0xFFFFFFFF); // 内容区
  static const sidebar = Color(0xFFF6F7FA); // 侧栏（无原生玻璃时的实色兜底）
  static const rail = Color(0xFFF4F7FA); // 右栏浅灰底

  /// 侧栏毛玻璃的边缘高光（42% 白，只此一条，没有叠色）。
  /// 桌面通透感由窗口底下的原生玻璃提供，Dart 侧不再叠白，否则会发奶；
  /// Web 没有原生玻璃，退回不透明的 [sidebar] 实色。
  static const glassEdge = Color(0x6BFFFFFF);
  static const canvasTint = Color(0xFFFBFBFB); // 浅灰内容底板
  static const splash = Color(0xFFF6F7FA); // 启动屏兜底实色

  /// 启动屏的玻璃层：85% 白压在原生玻璃上，透出一点桌面又不至于花。
  static const splashGlass = Color(0xD9F6F6F6);

  /// 聊天栏专用色，不进 [OndraSkin]（只有对话流用得到）。
  ///
  /// [userBubble] 是 `#3482ff1a`（蓝 10%）：用户的话用淡蓝打底，和 TA 的白卡
  /// 拉开一档；[answerInk] 是 `#000000e0`（88% 黑）：长段落看起来不发死。
  static const userBubble = Color(0x1A3482FF);
  static const answerInk = Color(0xE0000000);

  /// 输入框占位符 `#a6afbd`：偏冷的灰，比 `ink25` 更淡更蓝，压在纯白输入盒上不刺。
  static const placeholder = Color(0xFFA6AFBD);

  /// 发送键的蓝 `#2F7BFF`。
  ///
  /// 它**不**进 [accent]：空谷的强调色是黑的，整个应用只有这一处蓝——
  /// 因为「发送」是一个不可逆动作，值得用唯一的彩色去标记。再多一个蓝，
  /// 这个标记就失效了。
  static const sendBlue = Color(0xFF2F7BFF);

  /// 兼容旧名，值已对齐到新令牌。
  static const canvas = Color(0xFFFFFFFF);
  static const stage = Color(0xFFF6F6F6);
  static const pane = Color(0xFFF6F6F6);
  static const sideGlass = Color(0xFFF6F6F6);
  static const loginBg = Color(0xFFF6F6F6);

  /// 深色：只保留定义，2.0.0-alpha 不启用。
  static const darkCanvas = Color(0xFF10121A);
  static const darkSurface = Color(0xFF191C26);
  static const darkSideGlass = Color(0xFF20242D);
  static const darkRail = Color(0xFF151922);
  static const darkPane = Color(0xFF23272F);
  static const darkInk = Color(0xFFE2E4EA);
  static const darkInk60 = Color(0x99FFFFFF);
  static const darkInk40 = Color(0x66FFFFFF);
  static const darkLine = Color(0x1AFFFFFF);
  static const darkLineFaint = Color(0x14FFFFFF);

  /// 设备插画的固定色（不随主题变，它是「实物」）。
  static const deviceFrameTop = Color(0xFF3A3F47);
  static const deviceFrameBottom = Color(0xFF22262B);
  static const deviceScreenTop = Color(0xFF6FA8FF);
  static const deviceScreenMid = Color(0xFF9B7BFF);
  static const deviceScreenBottom = Color(0xFFFFC1A8);

  /// 应用图标与插画里的灰阶渐变（替换掉原来的蓝紫米三色）。
  static const brandGradient = [
    Color(0xFF3A3F47),
    Color(0xFF1C1F28),
    Color(0xFF0C0E12),
  ];
}

/// 圆角档位：4 / 6 / 8 / 10 / 12 / 16 / 26 / 999；外壳 8、卡片 12、面板 16。
class OndraRadius {
  const OndraRadius._();

  static const xs = 4.0;
  static const sm = 6.0;
  static const md = 8.0;
  static const lg = 10.0;
  static const xl = 12.0;
  static const panel = 16.0;
  static const modal = 26.0;
  static const pill = 999.0;

  static BorderRadius all(double v) => BorderRadius.circular(v);
}

/// 间距。基准 4。
class OndraSpace {
  const OndraSpace._();

  static const x1 = 4.0;
  static const x2 = 8.0;
  static const x3 = 12.0;
  static const x4 = 16.0;
  static const x5 = 24.0;
  static const x6 = 32.0;
  static const x7 = 48.0;
  static const x8 = 64.0;
}

/// 语义布局节奏：页面边距、区块间距、卡片内边距与行内间距只从这里取。
///
/// 上一轮各页各自写真值（页面底部 20/18/16、区块间距 12/18/22），
/// 同屏读起来没有统一呼吸感。这里把「页面边距 20（手机 16）、区块之间
/// 留 24、卡片内 16、块与块 16、行内 12」固定成一条基线；页面不再散落
/// 只属于自己的一组间距数字。
class OndraLayout {
  const OndraLayout._();

  /// 桌面页面左右边距。
  static const double pageHorizontal = 20;

  /// 手机页面左右边距。
  static const double pageHorizontalMobile = 16;

  /// 页面正文底部留白：最后一组内容不顶着窗口边缘。
  static const double pageBottom = 24;

  /// 页面内区块之间的间距。
  static const double sectionGap = 24;

  /// 同一区块内块与块（卡片/说明/操作区）之间的间距。
  static const double blockGap = 16;

  /// 卡片 / 面板内边距。
  static const double cardPadding = 16;

  /// 列表行之间的行内间距（标题与说明、说明与元数据）。
  static const double rowGap = 12;

  /// 统一页边距：桌面 20、手机 16，底部 24。
  static const EdgeInsets pageInsets = EdgeInsets.fromLTRB(
    pageHorizontal,
    0,
    pageHorizontal,
    pageBottom,
  );

  static const EdgeInsets mobilePageInsets = EdgeInsets.fromLTRB(
    pageHorizontalMobile,
    0,
    pageHorizontalMobile,
    pageBottom,
  );
}

/// 字重：可变字体直接按轴值给定，不做整数百位取整。
///
/// 全局基准 **330**，380 / 450 / 500 / 600 / 700 为语义分档；静态字体只能
/// 回落到 300 或 400，可变字体才能保留细而不虚的观感。
FontVariation ondraVariation(int w) => FontVariation('wght', w.toDouble());

/// 静态兜底：桌面端没装上 MiSans 时按整数档取最近字重。
FontWeight ondraWeight(int w) {
  if (w < 350) return FontWeight.w300;
  if (w < 450) return FontWeight.w400;
  if (w < 600) return FontWeight.w500;
  if (w < 700) return FontWeight.w600;
  return FontWeight.w700;
}

/// 字号阶梯：同类信息共用同一档，不在页面里散落 10.5 / 11.5 这类半档。
///
/// caption（时间、标签、辅助读数）11、meta（说明、对话框正文）12、
/// body（列表标题、正文）13、control（行标题、控件）14、
/// title（面板/页面内标题）16、pageTitle（页标题）20。
class OndraType {
  const OndraType._();

  static const double caption = 11;
  static const double meta = 12;
  static const double body = 13;
  static const double control = 14;
  static const double title = 16;
  static const double pageTitle = 20;
}

/// 阴影只保留承载层级的两种中性投影：
/// - [modal]：独立弹窗 / 浮层，两层中性黑，不带色相；
/// - [paper]：纸片贴着窗口边缘的一层极淡投影。
///
/// 发光（带色相的彩色 shadow / glow）不进这里——它属于别的品牌语言，
/// 「你现在看到的是哪一份」用边框和明度交代，不靠光晕。
class OndraShadows {
  const OndraShadows._();

  static const modal = <BoxShadow>[
    BoxShadow(color: Color(0x2E000000), spreadRadius: 1),
    BoxShadow(color: Color(0x59000000), blurRadius: 48, offset: Offset(0, 16)),
  ];

  static const paper = <BoxShadow>[
    BoxShadow(color: Color(0x0F000000), blurRadius: 10, offset: Offset(0, 1)),
  ];
}

/// 字重阶梯，按语义取用，不写裸数字。
///
/// 正文 330、副标/说明 380、页面标题 450、控件与列表项 500、强调 600。
class OndraWeight {
  const OndraWeight._();

  static const body = 330;
  static const subtle = 380;
  static const title = 450;
  static const control = 500;
  static const strong = 600;
}

/// 用户选中的抽象字体族。存的是 `general.fontFamily` 的稳定值，
/// 而不是某个平台的具体字体名：同一个选择在 Windows 与 macOS 上要落到
/// 各自系统自带的中文字体，不能把「微软雅黑」硬编码给 macOS。
String _ondraFontChoice = 'misans';

String get ondraFontChoice => _ondraFontChoice;

bool setOndraFontChoice(String choice) {
  if (!['misans', 'sans', 'serif', 'kai'].contains(choice)) return false;
  _ondraFontChoice = choice;
  return true;
}

/// 随包字体的资产路径。只有这一处写文件名；测试与文档都引它。
const String ondraFontAsset = 'assets/fonts/MiSansVF.ttf';

/// 主字体族。`misans` 用随包官方原版 MiSans（构建期打进包）；其余选项
/// 显式点名系统中文字体。生僻字的覆盖仍由 [ondraFontFallback] 兜住。
String get ondraFontFamily => switch (_ondraFontChoice) {
  'sans' => 'Microsoft YaHei',
  'serif' => 'Songti SC',
  'kai' => 'Kaiti SC',
  _ => 'MiSans',
};

/// 字体回退链：随包 MiSans 覆盖常用字（官方全量约 2.9 万字），但 CJK 扩展 B
/// 及以后的生僻字不在其中，仍靠这条链兜住——这是覆盖问题，不是加载问题。
///
/// 顺序按「目标平台默认中文字体」排：macOS 的苹方、iOS 的冬青黑、
/// Windows 的微软雅黑、Linux 的思源黑。**这是唯一真源**，主题层与
/// [ondraText] 都引用它，不要在别处再抄一份。
List<String> get ondraFontFallback {
  final common = <String>[
    'PingFang SC',
    'Hiragino Sans GB',
    'Microsoft YaHei',
    'Noto Sans CJK SC',
    'Source Han Sans SC',
  ];
  final preferred = switch (_ondraFontChoice) {
    'sans' => ['Microsoft YaHei', 'PingFang SC', 'Noto Sans CJK SC'],
    'serif' => [
      'Songti SC',
      'SimSun',
      'Noto Serif CJK SC',
      'Source Han Serif SC',
    ],
    'kai' => ['Kaiti SC', 'KaiTi', 'STKaiti', 'Noto Serif CJK SC'],
    _ => const <String>[],
  };
  return [
    ...preferred.where((font) => font != ondraFontFamily),
    ...common.where(
      (font) => font != ondraFontFamily && !preferred.contains(font),
    ),
    if (_ondraFontChoice == 'serif') 'Noto Sans CJK SC',
    if (_ondraFontChoice == 'kai') 'Noto Sans CJK SC',
  ];
}

/// 统一的文字构造：字号 / 字重 / 行高 / 字距。
///
/// 字重走 [FontVariation] 而非 [FontWeight]：只声明一个字重的可变字体，
/// 若靠 `fontWeight` 请求 w700，渲染层会补一次**合成加粗**（笔画变糊、
/// 字宽跳动）。显式给轴值既准确又避开合成。
///
/// 同时把 `fontWeight` 对齐到最近整数档：MiSans 子集只收了界面用字，
/// 生僻字会回退到系统字体，那时只有 `fontWeight` 起作用——两者不一致的话，
/// 一句话里会出现两种粗细。
///
/// **深色下会自动减细**（见 [OndraOptics]）：白字压黑底会把笔画往外「渗」一圈，
/// 同一个字重看起来粗 10%～15%。调用点仍然只写语义字重，减细由这一层统一做，
/// 页面里不需要为深色写第二份排版。
TextStyle ondraText(
  double size, {
  int weight = 330,
  Color? color,
  double? height,
  double? spacing,
}) {
  final int w = OndraOptics.weight(weight);
  return TextStyle(
    fontFamily: ondraFontFamily,
    // 显式给回退链：内嵌 MiSans 只收了界面用字，生僻字与符号靠这条链兜；
    // 仓库未附带字体文件时，整段文字也靠它落到系统中文字体。
    fontFamilyFallback: ondraFontFallback,
    fontSize: size,
    fontWeight: ondraWeight(w),
    fontVariations: [ondraVariation(w)],
    color: color,
    height: height,
    letterSpacing: spacing,
    // 中文在桌面上不该被强行撑开字距。
    leadingDistribution: TextLeadingDistribution.even,
  );
}
