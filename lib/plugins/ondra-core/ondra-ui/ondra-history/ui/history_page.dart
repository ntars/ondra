import 'package:material_ui/material_ui.dart' hide Text;

import '../../../../../app/i18n.dart';
import '../../../../../design/form_factor.dart';
import '../../../../../design/format.dart';
import '../../../../../design/text_i18n.dart';
import '../../ondra-settings/ui/settings_client.dart';
import '../../ondra-chat/ui/message_bubble.dart';

import '../../../../../design/glyph.dart';
import '../../../../../design/motion.dart';
import '../../../../../design/page_frame.dart';
import '../../../../../design/primitives.dart';
import '../../../../../design/reveal.dart';
import '../../../../../design/skin.dart';
import '../../../../../design/tokens.dart';
import '../../ondra-chat/ui/chat_client.dart';
import 'history_sessions.dart';

/// 历史对话：作为模块页时铺满内容槽，作为浮层时收成 520 宽的卡片。
///
/// 数据来自内核的会话库：每个会话一个目录，里面是 `session.v4.jsonl`
/// （追加写的 JSONL）。这一页只读——**会话的写入权在内核那边**，
/// 应用碰它就成了第二个真相来源。
class HistoryPage extends StatelessWidget {
  const HistoryPage({super.key});

  static Future<void> open(BuildContext context) {
    return Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: false,
        barrierColor: Colors.black.withValues(alpha: 0.32),
        transitionDuration: OndraMotion.durationOf(context, OndraMotion.snap),
        pageBuilder: (_, _, _) => const _HistoryOverlay(),
        transitionsBuilder: (_, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return OndraPage(
      title: '历史对话',
      padding: ondraIsMobile ? EdgeInsets.zero : OndraLayout.pageInsets,
      scroll: false,
      child: const _HistoryList(),
    );
  }
}

class _HistoryOverlay extends StatelessWidget {
  const _HistoryOverlay();

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    return Center(
      child: GestureDetector(
        // 拦住点在卡片上的那一下，别让它穿透到遮罩把浮层关掉。
        onTap: () {},
        child: Container(
          width: 520,
          height: 460,
          decoration: BoxDecoration(
            color: s.surface,
            borderRadius: BorderRadius.circular(OndraRadius.modal),
            boxShadow: OndraShadows.modal,
          ),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 12, 8),
                child: Row(
                  children: [
                    Text(
                      '历史对话',
                      style: ondraText(
                        OndraType.title,
                        weight: OndraWeight.control,
                        color: s.ink,
                        height: 22 / 16,
                      ),
                    ),
                    const Spacer(),
                    GlyphButton(
                      glyph: Glyphs.close,
                      tooltip: '关闭',
                      size: 28,
                      glyphSize: 16,
                      color: s.ink40,
                      onTap: () => Navigator.of(context).maybePop(),
                    ),
                  ],
                ),
              ),
              OndraHairline(color: s.lineFaint),
              const Expanded(
                child: Padding(
                  padding: EdgeInsets.all(8),
                  child: _HistoryList(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HistoryList extends StatelessWidget {
  const _HistoryList();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Object>(
    valueListenable: foregroundHistory,
    builder: (_, binding, _) => _RoleHistory(key: ObjectKey(binding)),
  );
}

class _RoleHistory extends StatefulWidget {
  const _RoleHistory({super.key});
  @override
  State<_RoleHistory> createState() => _HistoryListState();
}

class _HistoryListState extends State<_RoleHistory> {
  /// 会话列表：直接读内核落盘的会话库（`~/.ondra/dsh/sessions`）。
  /// 读不到就是空表——不摆「截图整理与重命名」这种演示标题。
  List<SessionSummary> _items = const [];
  bool _loading = true;

  /// 悬停到第几行；-1 表示没有。
  int _hover = -1;
  final _search = TextEditingController();
  bool _opening = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Widget _mobileList(OndraSkin s) {
    final query = _search.text.trim().toLowerCase();
    final matches = query.isEmpty
        ? _items
        : _items
              .where((item) => item.title.toLowerCase().contains(query))
              .toList();
    return Column(
      children: [
        if (_items.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: TextField(
              controller: _search,
              textInputAction: TextInputAction.search,
              onChanged: (_) => setState(() {}),
              style: ondraText(16, color: s.ink),
              cursorColor: s.ink,
              decoration: InputDecoration(
                hintText: t('搜索对话标题'),
                hintStyle: ondraText(OndraType.title, color: s.ink60),
                filled: true,
                fillColor: s.fillFaint,
                isDense: true,
                prefixIcon: Glyph(Glyphs.search, size: 18, color: s.ink60),
                suffixIcon: _search.text.isEmpty
                    ? null
                    : GlyphButton(
                        glyph: Glyphs.close,
                        tooltip: t('清除搜索'),
                        size: 28,
                        hitSize: 44,
                        glyphSize: 18,
                        color: s.ink60,
                        onTap: () => setState(_search.clear),
                      ),
                border: OutlineInputBorder(
                  borderSide: BorderSide.none,
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
          ),
        Expanded(
          child: RefreshIndicator(
            color: s.ink,
            backgroundColor: s.surface,
            onRefresh: _load,
            child: ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 20),
              itemCount: matches.isEmpty ? 1 : matches.length,
              itemBuilder: (context, i) {
                if (matches.isEmpty) {
                  if (_loading) {
                    return const Padding(
                      padding: EdgeInsets.symmetric(vertical: 10),
                      child: OndraSkeletonList(
                        rows: 5,
                        rowHeight: 64,
                        label: '正在读会话库',
                      ),
                    );
                  }
                  return Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 56,
                    ),
                    child: Text(
                      query.isNotEmpty
                          ? '没有匹配的对话'
                          : '还没有对话记录。发出第一条消息后，可以在这里回看。',
                      textAlign: TextAlign.center,
                      style: ondraText(
                        OndraType.body,
                        color: s.ink60,
                        height: 1.6,
                      ),
                    ),
                  );
                }
                final item = matches[i];
                return OndraReveal(
                  index: i,
                  child: OndraPressable(
                    onTap: () => _openSession(item),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 16,
                      ),
                      decoration: BoxDecoration(
                        border: Border(bottom: BorderSide(color: s.lineSoft)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: ondraText(
                                    16,
                                    weight: 500,
                                    color: s.ink,
                                    height: 1.4,
                                  ),
                                ),
                                const SizedBox(height: 5),
                                Text(
                                  _when(item.updatedAt.toLocal()),
                                  style: ondraText(
                                    OndraType.meta,
                                    color: s.ink60,
                                    height: 18 / 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Glyph(Glyphs.chevronRight, size: 18, color: s.ink45),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final items = await readSessions();
    if (!mounted) return;
    setState(() {
      _items = items;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    if (ondraIsMobile) return _mobileList(s);
    return OndraScroll(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_items.isEmpty)
            _loading
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: OndraSkeletonList(
                      rows: 5,
                      rowHeight: 54,
                      label: '正在读会话库',
                    ),
                  )
                : Padding(
                    padding: const EdgeInsets.symmetric(vertical: 48),
                    child: Column(
                      children: [
                        Text(
                          '还没有对话记录',
                          style: ondraText(
                            OndraType.title,
                            weight: OndraWeight.control,
                            color: s.ink,
                            height: 22 / 16,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '在中栏说第一句话，会话就会出现在这里。',
                          textAlign: TextAlign.center,
                          style: ondraText(
                            OndraType.meta,
                            color: s.ink60,
                            height: 18 / 12,
                          ),
                        ),
                      ],
                    ),
                  ),
          for (var i = 0; i < _items.length; i++) ...[
            if (i > 0) OndraHairline(color: s.lineFaint),
            MouseRegion(
              cursor: SystemMouseCursors.click,
              onEnter: (_) => setState(() => _hover = i),
              onExit: (_) => setState(() => _hover = -1),
              child: OndraPressable(
                onTap: () => _openSession(_items[i]),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    // 选中是 6% 灰底 + 加粗，不用颜色区分：单色界面里
                    // 「重」比「色」更稳，也不会和状态色打架。
                    color: _hover == i ? s.fillHover : Colors.transparent,
                    borderRadius: BorderRadius.circular(OndraRadius.md),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _items[i].title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ondraText(
                          OndraType.control,
                          weight: OndraWeight.control,
                          color: s.ink,
                          height: 20 / 14,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _subtitleOf(_items[i]),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ondraText(
                          OndraType.meta,
                          color: s.ink45,
                          height: 17 / 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// 打开一份会话的只读详情：按 id 从会话库里把正文读出来。
  ///
  /// 之前整行有 hover 高亮与点击光标、点了却没有任何反应——用户会以为
  /// 坏了。看历史是历史页的本职，读文件就够，不需要动右栏的活会话。
  Future<void> _openSession(SessionSummary item) async {
    final binding = foregroundHistory.value;
    if (_opening) return;
    if (ondraIsMobile) FocusManager.instance.primaryFocus?.unfocus();
    _opening = true;
    final List<HistoryEntry> entries;
    try {
      entries = await readSessionMessages(item.id, sourcePath: item.sourcePath);
    } finally {
      _opening = false;
    }
    if (!mounted || binding != foregroundHistory.value) return;
    final detail = ValueListenableBuilder<Object>(
      valueListenable: foregroundHistory,
      builder: (_, current, _) => binding == current
          ? _SessionDetailOverlay(title: item.title, entries: entries)
          : const _SessionDetailOverlay(title: '历史对话', entries: []),
    );
    if (ondraIsMobile) {
      await Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => detail));
      return;
    }
    await Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: false,
        barrierColor: Colors.black.withValues(alpha: 0.32),
        transitionDuration: OndraMotion.durationOf(context, OndraMotion.snap),
        pageBuilder: (_, _, _) => detail,
        transitionsBuilder: (_, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );
  }

  /// 副标题：什么时候 · 几句 · 哪个目录。
  /// 「几句」是**用户消息条数**，不是轮数也不是事件数——数错了就成了假信息。
  String _subtitleOf(SessionSummary item) {
    final parts = <String>[_when(item.updatedAt), '${item.messages} 句'];
    // Windows 路径用反斜杠，只按 / 拆会把整条 `D:\示例\测试项目`
    // 当成目录名（alpha.10 审查第 19 项）——两种分隔符都拆。
    final dir = item.cwd
        .split(RegExp(r'[/\\]'))
        .where((s) => s.isNotEmpty)
        .lastOrNull;
    if (dir != null && dir.isNotEmpty) parts.add(dir);
    return parts.join(' · ');
  }

  /// 今天 / 昨天给出时刻，更早给出统一日期：统一走 [ondraWhen]。
  static String _when(DateTime t) => ondraWhen(t);
}

/// 一份会话的只读详情：520 宽的卡片，里面是按时间排的消息流。
class _SessionDetailOverlay extends StatelessWidget {
  const _SessionDetailOverlay({required this.title, required this.entries});

  final String title;
  final List<HistoryEntry> entries;

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    if (ondraIsMobile) {
      return Material(
        color: s.surface,
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 4, 18, 4),
                child: Row(
                  children: [
                    GlyphButton(
                      glyph: Glyphs.chevronLeft,
                      hitSize: 48,
                      glyphSize: 22,
                      color: s.ink,
                      tooltip: t('返回历史对话'),
                      onTap: () => Navigator.of(context).pop(),
                    ),
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ondraText(
                          OndraType.title,
                          weight: OndraWeight.strong,
                          color: s.ink,
                          height: 22 / 16,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: entries.isEmpty
                    ? Center(
                        child: Text(
                          '读不到这份会话的正文',
                          style: ondraText(
                            OndraType.body,
                            color: s.ink60,
                          ),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                        itemCount: entries.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 14),
                        itemBuilder: (context, i) => OndraMessageBubble(
                          mine: entries[i].role == 'user',
                          text: entries[i].displayText,
                          fontSize:
                              settingsClient.number('general.fontSize') *
                              16 /
                              14,
                        ),
                      ),
              ),
            ],
          ),
        ),
      );
    }
    return Center(
      child: GestureDetector(
        // 拦住点在卡片上的那一下，别让它穿透到遮罩把详情关掉。
        onTap: () {},
        child: Container(
          width: 520,
          height: 560,
          decoration: BoxDecoration(
            color: s.surface,
            borderRadius: BorderRadius.circular(OndraRadius.modal),
            boxShadow: OndraShadows.modal,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 12, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: ondraText(
                              OndraType.title,
                              weight: OndraWeight.control,
                              color: s.ink,
                              height: 22 / 16,
                            ),
                          ),
                          Text(
                            entries.isEmpty ? '' : '${entries.length} 条消息',
                            style: ondraText(
                              OndraType.meta,
                              color: s.ink45,
                              height: 17 / 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    GlyphButton(
                      glyph: Glyphs.close,
                      tooltip: t('关闭'),
                      size: 28,
                      glyphSize: 16,
                      color: s.ink40,
                      onTap: () => Navigator.of(context).maybePop(),
                    ),
                  ],
                ),
              ),
              OndraHairline(color: s.lineFaint),
              Expanded(
                child: entries.isEmpty
                    ? Center(
                        child: Text(
                          '读不到这份会话的正文',
                          style: ondraText(
                            OndraType.meta,
                            color: s.ink60,
                            height: 18 / 12,
                          ),
                        ),
                      )
                    : OndraScroll(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (final e in entries) _EntryBubble(e: e),
                            ],
                          ),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 详情里的一条消息。用户靠左实底、助手靠左淡底——历史是回看，
/// 不复制聊天栏的左右对话版式，读起来更像一篇文章。
class _EntryBubble extends StatelessWidget {
  const _EntryBubble({required this.e});

  final HistoryEntry e;

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    final isUser = e.role == 'user';
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isUser ? '你' : '空谷',
            style: ondraText(
              OndraType.caption,
              weight: OndraWeight.control,
              color: s.ink40,
              height: 16 / 11,
            ),
          ),
          const SizedBox(height: 4),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: isUser ? s.fillFaint : Colors.transparent,
              borderRadius: BorderRadius.circular(OndraRadius.md),
            ),
            child: Text(
              e.displayText,
              style: ondraText(
                OndraType.body,
                color: s.ink80,
                height: 20 / 13,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
