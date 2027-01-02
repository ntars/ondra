import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show Listenable, listEquals;
import 'package:flutter/services.dart' show PlatformException;
import 'package:material_ui/material_ui.dart' hide Text;

import '../design/avatar_crop.dart';
import '../design/dialog.dart';
import '../design/form_factor.dart';
import '../design/skin.dart';

import 'home_dir.dart';
import 'platform_capabilities.dart';
import 'avatar_stub.dart' if (dart.library.io) 'avatar_io.dart' as platform;

/// 上层装配的「角色绑定」能力：读出当前角色身份，并在角色变化时通知。
///
/// `lib/app/` 不认识人设客户端；组合根（`lib/app/ondra_app.dart`）把
/// `personaClient` 翻译成这个端口注入。头像店只依赖端口，因此不再反向
/// import `lib/plugins/`。
class AvatarRoleBinding {
  const AvatarRoleBinding({required this.identity, required this.listenable});

  /// 当前角色身份快照：跨角色切换后取值必不相同，用于丢弃迟到回调。
  final Object Function() identity;

  /// 角色变化通知源；选图期间挂上，结束后摘掉。
  final Listenable listenable;
}

/// 人设头像的唯一来源。
///
/// 规则只有两条：
/// 1. **默认是一张 PNG**（白底黑线条，`assets/brand/avatar-default.png`），
///    和品牌标记同一枚笔迹，但它是图，不是绘制出来的组件——用户能替换的东西
///    必须先是一个「文件」，否则「默认」和「自定义」是两套渲染路径，切换时
///    尺寸、裁剪、边距都会跳一下。
/// 2. **用户可以换**：选一张本地图片，原生侧居中裁成正方形、缩到 512 并写成
///    当前角色目录的 `avatar.png`，原角色保留旧头像。没有文件就显示默认图。
///
/// 为什么裁切与缩放在原生侧做：Flutter 没有图像编码器，硬做要引一个图像库；
/// 而 AppKit 本来就要弹 NSOpenPanel，顺手用 CoreGraphics 画一张 512 的 PNG，
/// 既不多一个依赖，也保证落盘的就是最终尺寸（不会每次启动读一张 8MB 的原图）。
class AvatarStore extends ChangeNotifier {
  AvatarStore({Future<ui.Image?> Function()? chooseImage})
    : _chooseImage = chooseImage ?? platform.avatarImagePicker;

  final Future<ui.Image?> Function()? _chooseImage;

  /// 组合根注入的角色绑定；未注入时（例如单元测试）不做角色切换保护。
  AvatarRoleBinding? roleBinding;
  bool _picking = false;
  int _revision = 0;

  /// 默认头像：白底 + 黑笔迹，1024 正方形。
  static const String defaultAsset = 'assets/brand/avatar-default.png';

  /// 自定义头像的字节。`null` 表示用默认图。
  Uint8List? _bytes;
  String? _directory;
  bool get _ready => !platform.requiresAvatarRole || _directory != null;

  /// Never project one role's avatar while the next profile is being restored.
  void bindDesktop(String? directory) {
    if (_directory != directory) _revision++;
    _directory = directory;
    reload();
  }

  Uint8List? get bytes => _bytes;

  bool get isCustom => _bytes != null;

  /// 启动时读一次。失败就保持默认图——头像读不出来不该拦住启动。
  void reload() {
    final next = _ready ? platform.readAvatarBytes(_directory) : null;
    if (next == null && _bytes == null) return;
    _bytes = next;
    notifyListeners();
  }

  /// 弹原生选择框。用户取消时什么都不变，成功了立刻换图。
  ///
  /// 返回 `false` 表示「没换」（取消 / 平台不支持），调用方不需要分辨原因。
  bool get pickerSupported => _ready && ondraCapabilities.avatarPicker;

  /// 选图和确认期间一次只受理一个请求。返回 false 时调用方无需更新界面。
  Future<bool> pick(BuildContext context) async {
    if (!pickerSupported || _picking) return false;
    final android = ondraIsAndroid;
    final owner = _directory ?? (android ? ondraUserDataRoot : null);
    final revision = _revision;
    // 安卓内置头像没有桌面目录绑定。切换再切回也要丢弃原来的请求。
    // 角色身份与变化通知来自组合根注入的端口，`lib/app/` 不引插件实现。
    final binding = android ? roleBinding : null;
    final role = binding?.identity();
    void checkRole() {
      if (role != binding!.identity()) {
        _revision++;
      }
    }

    if (binding != null) binding.listenable.addListener(checkRole);
    bool current() =>
        context.mounted &&
        revision == _revision &&
        (!android || ModalRoute.of(context)?.isCurrent != false);
    _picking = true;
    var error = '图片无法打开，请换一张图片。';
    try {
      final choose = _chooseImage;
      if (choose == null) {
        // 桌面与 macOS：原生侧裁切落盘，流程与原来一致。
        if (!await platform.pickAvatar(owner) || revision != _revision) {
          return false;
        }
      } else {
        if (owner == null) return false;
        final image = await choose();
        if (image == null) return false;
        try {
          if (!context.mounted || !current()) return false;
          error = '头像保存失败，原头像已保留。';
          final png = await cropAvatar(context, image);
          // 选图、取景和 PNG 编码都可能跨越角色切换。即使切回，也要重新确认。
          if (png == null || !current()) return false;
          platform.writeAvatar(owner, png);
          if (android) {
            final saved = platform.readAvatarBytes(owner);
            if (!listEquals(saved, png)) {
              error = '头像读取失败，请重试。';
              throw const FormatException();
            }
            _bytes = saved;
            notifyListeners();
            return true;
          }
        } finally {
          image.dispose();
        }
      }
      reload();
      return true;
    } on Exception catch (e) {
      if (android && e is PlatformException && e.code == 'avatar_size') {
        error = '图片太大，请选择不超过 16 MB 的图片。';
      }
      if (context.mounted && current()) {
        OndraToast.show(context, error, ok: false);
      }
      return false;
    } finally {
      binding?.listenable.removeListener(checkRole);
      _picking = false;
    }
  }

  /// 恢复默认图。文件删掉，不是「把默认图复制成自定义图」——后者的语义是
  /// 「用户选了一张和默认一模一样的图」，之后换默认图它就跟不上了。
  void reset() {
    if (!_ready) return;
    _revision++;
    platform.clearAvatar(_directory);
    reload();
  }

  @override
  void dispose() {
    _revision++;
    super.dispose();
  }
}

/// 只投影当前对话的头像。
final AvatarStore avatarStore = AvatarStore();

/// 人设头像：圆形，内容是**一张图**，不是画出来的标记。
///
/// 为什么头像单独是圆的：它是「人」，不是「应用」。同一枚标记，
/// 方的读作产品，圆的读作角色。
///
/// 默认图是 `assets/brand/avatar-default.png`（白底黑笔迹的 1024 方图），
/// 用户可以在设置里为当前角色选择本地图片（见 [AvatarStore]）。
///
/// 底色**固定白**、不随主题反色：这是刻意的取舍。反色意味着默认图在深色下
/// 要换成另一张（或现场再画一遍），用户自己上传的图又没法反色——「默认」和
/// 「自定义」会变成两套观感。统一白底之后，头像在深色界面里是一枚亮的小圆，
/// 反而更像一张台面上的人像卡。深色下的观感由 1px `lineCard` 描边收边。
class OndraAvatar extends StatelessWidget {
  const OndraAvatar({super.key, this.size = 28});

  final double size;

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    return AnimatedBuilder(
      animation: avatarStore,
      builder: (context, _) {
        final custom = avatarStore.bytes;
        return Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            // 图未解码完成时露出的底色：与默认图的白底同色，不会闪一下深圆。
            color: const Color(0xFFFFFFFF),
            border: Border.all(color: s.lineCard),
          ),
          child: ClipOval(
            child: custom == null
                ? Image.asset(
                    AvatarStore.defaultAsset,
                    width: size,
                    height: size,
                    fit: BoxFit.cover,
                  )
                : Image.memory(
                    custom,
                    width: size,
                    height: size,
                    fit: BoxFit.cover,
                    // A frame of the previous role is worse than a blank while decoding.
                    gaplessPlayback: false,
                  ),
          ),
        );
      },
    );
  }
}
