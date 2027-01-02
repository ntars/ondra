import 'dart:typed_data';

import 'package:material_ui/material_ui.dart' hide Text;
import 'package:ondra/app/data_maintenance.dart';
import 'package:ondra/design/skin.dart';

import 'appearance_data.dart';
import 'appearance_stub.dart'
    if (dart.library.io) 'appearance_io.dart'
    as store;
export 'appearance_data.dart';

double mobileCoverHeight(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  return (size.width * .32).clamp(
    96.0,
    (size.height * .22).clamp(96.0, 132.0),
  );
}

/// 仅缓存当前会话。切换、恢复或清空时废弃未完成的读取。
class MobileAppearances extends ChangeNotifier {
  MobileAppearances() {
    dataMaintenance.addListener(_refresh);
  }

  RoleAppearance? _active;
  bool loading = false;
  void _refresh() {
    _active = null;
    loading = false;
    notifyListeners();
  }

  Color? ring(String id) =>
      dataMaintenance.locked ? null : store.settings(id).card.color;

  RoleAppearance forRole(String id) {
    if (dataMaintenance.locked) return const RoleAppearance();
    final current = store.settings(id);
    if (current.invalid) {
      _active = null;
      loading = false;
      return current;
    }
    if (_active?.version == current.version) return _active!;
    _active = current;
    loading = current.card.missing || current.chat.missing;
    if (loading) {
      store.loadImages(id, current).then((loaded) {
        if (!identical(current, _active)) return;
        _active = loaded;
        loading = false;
        notifyListeners();
      });
    }
    return current;
  }

  Future<void> apply(
    String id,
    RoleAppearance original,
    RoleAppearance next,
    bool Function() valid,
  ) async {
    final saved = await store.save(id, original, next, valid);
    if (valid()) {
      _active = saved;
      notifyListeners();
    }
  }
}

final mobileAppearances = MobileAppearances();

class AppearanceImage extends StatelessWidget {
  const AppearanceImage(this.bytes, {super.key});
  final Uint8List bytes;

  @override
  Widget build(BuildContext context) => Image.memory(
    bytes,
    fit: BoxFit.cover,
    excludeFromSemantics: true,
    errorBuilder: (_, _, _) => const SizedBox.shrink(),
  );
}

/// 纯色或图片统一叠一层与主题相反的纸色遮罩，保证正文和按钮可读。
class AppearanceBackdrop extends StatelessWidget {
  const AppearanceBackdrop({super.key, required this.layer, this.paper});
  final AppearanceLayer layer;
  final Color? paper;

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    final base = paper ?? (s.dark ? s.canvasTint : s.rail);
    final color = layer.color;
    final image = layer.image;
    if (image == null) {
      return ColoredBox(
        color: color == null
            ? base
            : Color.alphaBlend(
                color.withValues(alpha: s.dark ? .16 : .30),
                base,
              ),
      );
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        AppearanceImage(image),
        ColoredBox(color: base.withValues(alpha: s.dark ? .84 : .80)),
      ],
    );
  }
}

/// 只覆盖消息区。编辑器也使用同一套深浅遮罩。
class ChatBackground extends StatelessWidget {
  const ChatBackground({super.key, required this.layer, required this.child});
  final AppearanceLayer layer;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fill(
          child: IgnorePointer(child: AppearanceBackdrop(layer: layer)),
        ),
        child,
      ],
    );
  }
}
