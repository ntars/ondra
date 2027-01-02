import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:material_ui/material_ui.dart' hide Text;

import '../../../../../design/text_i18n.dart';

import '../../../../../app/android_native.dart';
import '../../../../../app/background_startup.dart';
import '../../../../../app/platform_capabilities.dart';
import '../../../../../design/dialog.dart';

import '../../../../../design/page_frame.dart';
import '../../../../../design/primitives.dart';
import '../../../../../design/skin.dart';
import '../../../../../design/tokens.dart';
import 'transfer_actions.dart';
import 'transfer_model.dart';

/// 导入导出：把「空谷知道的东西」搬进来、搬出去。
///
/// 这一页存在的理由很具体：记忆与人设是用户自己的资产，不能只躺在应用私有的
/// 数据库里。导出一律是**明文**（Markdown / JSON / 一个能看见内容的目录），
/// 换一台机器、换一个工具都读得懂；导入按 id 与文本双重去重，重复导入同一份
/// 文件不会长出两套记忆。
///
/// 三条动作都落到真实文件系统上：导出会真的写出文件（写完回读校验不是空的），
/// 导入会真的写库（写之前先存一份备份）。浏览器预览里则每个动作都如实说做不到——
/// 点完却什么都没发生，比直接说不支持更糟。
class TransferPage extends StatefulWidget {
  const TransferPage({super.key});

  @override
  State<TransferPage> createState() => _TransferPageState();
}

class _TransferPageState extends State<TransferPage> {
  TransferSnapshot? _snapshot;
  bool _busy = false;
  String _message = '';
  bool _messageOk = true;
  String? _lastPath;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final snapshot = await transferLoader();
      if (mounted) setState(() => _snapshot = snapshot);
    } catch (e) {
      if (mounted) {
        setState(() {
          _message = '读取失败：$e';
          _messageOk = false;
        });
      }
    }
  }

  /// 所有动作都走这一个壳：置忙 → 执行 → 重读统计 → 把引擎的原话显示出来。
  Future<void> _run(Future<TransferResult?> Function() action) async {
    if (_busy) return;
    if (mobileStartupPending.value) {
      OndraToast.show(context, '正在准备本机资料，请稍后重试。');
      return;
    }
    setState(() {
      _busy = true;
      _message = '';
      _lastPath = null;
    });
    try {
      final result = await action();
      if (result == null || !mounted) return;
      setState(() {
        _message = result.message;
        _messageOk = result.ok;
        _lastPath = ondraCapabilities.androidDocuments ? null : result.path;
      });
      try {
        final snapshot = await transferLoader();
        if (mounted) setState(() => _snapshot = snapshot);
      } catch (e) {
        // 动作成功但刷新失败时保留产出路径，不能让用户误以为文件没写出。
        if (mounted) {
          setState(() {
            _message += '\n统计刷新失败：$e';
            _messageOk = false;
          });
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _message = '操作失败：$e';
          _messageOk = false;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 安卓/没有文件面板的环境上，导入导出的五个入口全都依赖系统文件面板。
  /// 不加守卫的话用户看到的是 osascript 的 ProcessException 原文。
  bool _pickerAvailable() => ondraCapabilities.documentPicker;

  Future<TransferResult?> _saveDocument(
    TransferExportBundle create,
    String name,
  ) => exportAndroidDocument((dir) async {
    final result = await create(dir);
    if (result.ok && result.path == null) {
      throw const FormatException('没有生成可保存的文件。');
    }
    return (
      result: result.ok
          ? TransferResult(ok: true, message: '文件已保存到所选位置', count: result.count)
          : result,
      path: result.ok ? result.path : null,
    );
  }, archiveName: name);

  Future<void> _noticeNoPicker() async {
    OndraToast.show(context, '这台系统还没有文件选择面板：导入导出需要桌面版。', ok: false);
  }

  Future<void> _exportMemories(TransferFormat format) => !_pickerAvailable()
      ? _noticeNoPicker()
      : _run(() async {
          final choices = await transferShareableMemories();
          if (!mounted) return null;
          if (choices.isEmpty) return const TransferResult.fail('当前没有可分享的记忆。');
          final selected = await _chooseSharedMemories(choices);
          if (selected == null || !mounted) return null;
          if (ondraCapabilities.androidDocuments) {
            return _saveDocument(
              (dir) => transferExportSharedMemory(dir, format, selected),
              'Ondra-memory.zip',
            );
          }
          final dir = await transferPickDirectory('选择保存这份分享的目录');
          return dir == null
              ? null
              : await transferExportSharedMemory(dir, format, selected);
        });

  Future<List<ShareableMemory>?> _chooseSharedMemories(
    List<ShareableMemory> choices,
  ) {
    final selected = <ShareableMemory>{};
    return OndraDialog.show<List<ShareableMemory>>(
      context,
      StatefulBuilder(
        builder: (context, setSelection) => OndraDialog(
          title: '选择要分享的记忆',
          body: '对方会看到勾选的正文。',
          content: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.4,
            ),
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: choices.length,
              itemBuilder: (_, i) {
                final fact = choices[i];
                return CheckboxListTile(
                  title: Text(fact.text),
                  value: selected.contains(fact),
                  onChanged: (value) => setSelection(() {
                    if (value == true) {
                      selected.add(fact);
                    } else {
                      selected.remove(fact);
                    }
                  }),
                );
              },
            ),
          ),
          actions: [
            const OndraDialogButton(label: '取消'),
            OndraDialogButton(
              label: '分享所选（${selected.length}）',
              filled: true,
              enabled: selected.isNotEmpty,
              closeAfter: false,
              onTap: () => OndraDialog.close(
                context,
                choices.where(selected.contains).toList(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _exportBundle() => !_pickerAvailable()
      ? _noticeNoPicker()
      : _run(() async {
          if (ondraCapabilities.androidDocuments) {
            return _saveDocument(transferExportBundle, 'Ondra-personas.zip');
          }
          final dir = await transferPickDirectory('选择要把人设与偏好导出到哪里');
          return dir == null ? null : await transferExportBundle(dir);
        });

  Future<void> _exportArchive() => !_pickerAvailable()
      ? _noticeNoPicker()
      : _run(() async {
          if (ondraCapabilities.androidDocuments) {
            return _saveDocument(transferExportArchive, 'Ondra-backup.zip');
          }
          final dir = await transferPickDirectory('选择要把全部数据导出到哪里');
          return dir == null ? null : await transferExportArchive(dir);
        });

  Future<void> _importFile(List<String> extensions) => !_pickerAvailable()
      ? _noticeNoPicker()
      : _run(() async {
          if (ondraCapabilities.androidDocuments) {
            return importAndroidDocument(extensions, transferImport);
          }
          final path = await transferPickFile('选择要导入的文件', extensions);
          return path == null ? null : await transferImport(path);
        });

  Future<void> _importDir() => !_pickerAvailable()
      ? _noticeNoPicker()
      : _run(() async {
          if (ondraCapabilities.androidDocuments) {
            final proceed = await OndraDialog.show<bool>(
              context,
              const OndraDialog(
                title: '导入空谷资料？',
                body: '请只选择可信的空谷导出包。导入人设或完整资料会覆盖同名数据，导入备份只会增加快照。',
                actions: [
                  OndraDialogButton(label: '取消'),
                  OndraDialogButton(label: '选择文件', filled: true, value: true),
                ],
              ),
            );
            if (proceed != true || !mounted) return null;
            return importAndroidArchive(transferImport);
          }
          final path = await transferPickDirectory('选择要导入的人设包目录');
          return path == null ? null : await transferImport(path);
        });

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    final snap = _snapshot;

    return OndraPage(
      title: '导入导出',
      subtitle: '明文进出，全部在本机完成',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Inventory(snapshot: snap, busy: _busy),
          if (_message.isNotEmpty) ...[
            const SizedBox(height: 12),
            _ResultStrip(
              text: _message,
              ok: _messageOk,
              path: _lastPath,
              onReveal: _lastPath == null
                  ? null
                  : () {
                      final path = _lastPath!;
                      _run(() => transferReveal(path));
                    },
            ),
          ],
          const SizedBox(height: 18),
          OndraSection(
            title: '导入',
            child: Column(
              children: [
                OndraSettingRow(
                  title: '记忆文件',
                  desc: snap == null ? '读取中…' : '同一条记忆不会长出两份；写库前会自动存一份备份',
                  value: 'JSON / MD',
                  chevron: true,
                  disabled: _busy,
                  onTap: () => _importFile(const ['json', 'md', 'markdown']),
                  showDivider: true,
                ),
                OndraSettingRow(
                  title: ondraCapabilities.androidDocuments ? '空谷资料包' : '人设包',
                  desc: ondraCapabilities.androidDocuments
                      ? '选择导出的人设与偏好、备份或完整资料 ZIP 文件'
                      : '导出时生成的那个目录，原样搬回来即可',
                  value: ondraCapabilities.androidDocuments ? 'ZIP' : '目录',
                  chevron: true,
                  disabled: _busy,
                  onTap: _importDir,
                  showDivider: true,
                ),
                OndraSettingRow(
                  title: '偏好设置',
                  desc: '主题、语言等偏好；同名项以文件为准',
                  value: 'JSON',
                  chevron: true,
                  disabled: _busy,
                  onTap: () => _importFile(const ['json']),
                  showDivider: false,
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          OndraSection(
            title: '导出',
            child: Column(
              children: [
                OndraSettingRow(
                  title: '分享记忆（Markdown）',
                  desc: snap == null ? '读取中…' : '勾选要分享的当前事实，对方只会看到这些正文',
                  value: snap == null ? '' : '${snap.facts} 条',
                  chevron: true,
                  disabled: _busy,
                  onTap: () => _exportMemories(TransferFormat.markdown),
                  showDivider: true,
                ),
                OndraSettingRow(
                  title: '分享记忆（JSON）',
                  desc: '只带勾选的事实正文，可导入另一份资料',
                  value: 'JSON',
                  chevron: true,
                  disabled: _busy,
                  onTap: () => _exportMemories(TransferFormat.json),
                  showDivider: true,
                ),
                OndraSettingRow(
                  title: '人设与偏好',
                  desc: snap == null
                      ? '读取中…'
                      : snap.personaPacks == 0
                      ? '人设还是内置那份，只有偏好会被带走'
                      : '含 ${snap.personaPacks} 个人设包与全部偏好',
                  value: ondraCapabilities.androidDocuments ? 'ZIP' : '目录',
                  chevron: true,
                  disabled: _busy,
                  onTap: _exportBundle,
                  showDivider: true,
                ),
                OndraSettingRow(
                  title: '全部数据',
                  desc: '当前对话、记忆、偏好与人设；不含内核装配层和密钥',
                  value: snap == null ? '' : '${snap.snapshotCount} 份备份',
                  chevron: true,
                  disabled: _busy,
                  onTap: _exportArchive,
                  showDivider: false,
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Text(
            ondraCapabilities.androidDocuments
                ? '导出文件未加密。请保存在可信的位置。'
                : '导出的记忆是明文，存放位置请自己挑；空谷不会上传任何内容。'
                      '导入会写进本机记忆库，所以动手前先存一份备份——这台机器上的东西，'
                      '应该由你决定它去哪。',
            style: ondraText(
              ondraCapabilities.androidDocuments
                  ? OndraType.body
                  : OndraType.caption,
              color: ondraCapabilities.androidDocuments ? s.ink60 : s.ink25,
              height: ondraCapabilities.androidDocuments ? 19 / 13 : 16 / 11,
            ),
          ),
        ],
      ),
    );
  }
}

/// 「本机现在有什么」。
///
/// 先给数字再给动作：读者据此判断「点下去会导出一份空文件还是真的记忆」，
/// 不用点完才发现。数字全是真读的，没有一项是估的。
class _Inventory extends StatelessWidget {
  const _Inventory({required this.snapshot, required this.busy});

  final TransferSnapshot? snapshot;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    final snap = snapshot;

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: s.surface,
        borderRadius: BorderRadius.circular(OndraRadius.lg),
        border: Border.all(color: s.lineCard),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                '本机现在有',
                style: ondraText(
                  OndraType.caption,
                  weight: 600,
                  color: s.ink40,
                  height: 14 / 11,
                ),
              ),
              const Spacer(),
              if (busy)
                Text(
                  '处理中…',
                  style: ondraText(OndraType.caption, color: s.ink30),
                )
              else if (snap != null && snap.note.isNotEmpty)
                Text(
                  '部分读不到',
                  style: ondraText(OndraType.caption, color: s.ink30),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Num(value: snap == null ? '—' : '${snap.facts}', label: '条记忆'),
              _Num(value: snap == null ? '—' : '${snap.raws}', label: '条原文'),
              _Num(
                value: snap == null ? '—' : '${snap.sessions}',
                label: '份对话',
              ),
              _Num(
                value: snap == null ? '—' : snap.dataText,
                label: '本机数据',
                last: true,
              ),
            ],
          ),
          if (snap != null && snap.note.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              snap.note,
              style: ondraText(
                OndraType.caption,
                color: s.ink30,
                height: 16 / 11,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Num extends StatelessWidget {
  const _Num({required this.value, required this.label, this.last = false});

  final String value;
  final String label;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: ondraText(
              17,
              weight: 500,
              color: s.ink,
              height: 22 / 17,
            ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: ondraText(
              OndraType.caption,
              color: s.ink30,
              height: 14 / 11,
            ),
          ),
        ],
      ),
    );
  }
}

/// 动作结果条。
///
/// 成功后把产出路径也列出来，并给一个「在访达中显示」：用户点完导出，
/// 下一个问题一定是「东西在哪」，不该让他自己去找。
class _ResultStrip extends StatelessWidget {
  const _ResultStrip({
    required this.text,
    required this.ok,
    this.path,
    this.onReveal,
  });

  final String text;
  final bool ok;
  final String? path;
  final VoidCallback? onReveal;

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: ok ? s.fillFaint : s.fillHover,
        borderRadius: BorderRadius.circular(OndraRadius.md),
        border: Border.all(color: ok ? s.lineFaint : s.lineCard),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              OndraStatusDot(
                color: ok ? OndraColor.accent : OndraColor.danger,
                size: 6,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  text,
                  style: ondraText(
                    OndraType.meta,
                    color: ok ? s.ink60 : OndraColor.danger,
                    height: 17 / 12,
                  ),
                ),
              ),
            ],
          ),
          if (path != null) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text(
                    _shortPath(path!),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ondraText(
                      OndraType.caption,
                      color: s.ink30,
                      height: 16 / 11,
                    ),
                  ),
                ),
                if (onReveal != null)
                  OndraLinkButton(
                    label: defaultTargetPlatform == TargetPlatform.macOS
                        ? '在访达中显示'
                        : '在文件夹中显示',
                    fontSize: OndraType.caption,
                    color: s.ink45,
                    onTap: onReveal!,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// 长路径从左边截：真正有信息的是最后两级（文件名、它所在的目录）。
  String _shortPath(String path) {
    final parts = path.split('/').where((e) => e.isNotEmpty).toList();
    if (parts.length <= 3) return path;
    return '…/${parts.sublist(parts.length - 3).join('/')}';
  }
}
