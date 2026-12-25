import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ondra/app/notifier.dart';
import 'package:ondra/design/dialog.dart';
import 'package:ondra/design/theme.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/ambient_rail.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/chat_client.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/chat_history_stub.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/relationship_reading.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/reply_window.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/role_inbox.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/role_picker.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-settings/ondra-persona/ui/persona_client.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-settings/ui/profile_config_io.dart';

import 'support/form_factor.dart';
import 'support/role_bundle.dart';

class _DropConnection extends UnavailableTransport {
  final drop = Completer<void>();
  final attempts = <String>[];

  @override
  bool get isConnected => true;

  @override
  Stream<String> send(
    String text, {
    List<ChatAttachment> attachments = const [],
  }) async* {
    attempts.add(text);
    await drop.future;
    throw StateError('连接已断开');
  }
}

void main() {
  testWidgets('十人列表能搜索、显示未读、阻止重复切换，保存失败后仍可继续', (tester) async {
    final path = Platform.environment['ONDRA_PICKER_SNAPSHOT'];
    if (path != null) {
      await tester.runAsync(() async {
        final fonts = FontLoader('MiSans')
          ..addFont(rootBundle.load('assets/fonts/MiSansVF.ttf'));
        await fonts.load();
      });
    }
    await tester.binding.setSurfaceSize(const Size(560, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const names = ['夏柠柒', '陈知夏', '林澈', '沈听晚', '季南风', '阿梨', '许言'];
    final roles = RoleBundle({
      for (var i = 0; i < 11; i++)
        'role-$i': i < names.length ? names[i] : '访客$i',
    });
    final ready = Completer<void>();
    var attempts = 0;
    final personas =
        PersonaClient(
            home: '',
            bundle: roles,
            configWriter: (_, _, _) => ++attempts > 1,
          )
          ..activateChat = (id, save) async {
            await ready.future;
            await save();
          };
    await personas.load();
    expect(personas.packs, hasLength(10));
    final inbox = RoleInbox();
    for (final i in [1, 2, 3, 5]) {
      inbox.put('role-$i', (
        unread: i == 1
            ? 3
            : i == 5
            ? 1
            : 0,
        online: i < 3,
        busy: i == 2,
        muted: i == 3,
        starting: false,
        error: null,
      ));
    }
    final boundary = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ondraTheme(Brightness.light),
          home: const Scaffold(),
        ),
      ),
    );
    final dialog = OndraDialog.show<void>(
      tester.element(find.byType(Scaffold)),
      RolePicker(personas: personas, inbox: inbox),
    );
    await tester.pumpAndSettle();
    expect(find.text('3'), findsOneWidget);
    expect(find.text('正在回复'), findsOneWidget);
    expect(find.text('已暂停后台活动'), findsOneWidget);
    if (path != null) {
      final render =
          boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final shot = await render.toImage(pixelRatio: 1.5);
        final data = await shot.toByteData(format: ui.ImageByteFormat.png);
        shot.dispose();
        File(path).writeAsBytesSync(data!.buffer.asUint8List());
      });
    }
    final search = find.byType(TextField);
    await tester.enterText(search, '访客10');
    await tester.pump();
    expect(find.text('没有匹配的角色'), findsOneWidget);
    await tester.enterText(search, '访客9');
    await tester.pump();
    final target = find.byKey(const ValueKey('chat-role-role-9'));
    await tester.tap(target);
    await tester.pump();
    expect(find.text('正在连接…'), findsOneWidget);
    await tester.tap(target);
    ready.complete();
    await tester.pumpAndSettle();
    expect(attempts, 1);
    expect(personas.active.id, 'role-0');
    expect(find.textContaining('未保存'), findsOneWidget);
    await tester.tap(target);
    await tester.pumpAndSettle();
    await dialog;
    expect(personas.active.id, 'role-9');
    expect(personas.generation, 1);
    expect(find.byType(RolePicker), findsNothing);
  });

  for (final earlyReturn in [false, true]) {
    testWidgets(
      earlyReturn ? '五人轮换切回来后才收到发送失败，立即恢复本人草稿和附件' : '切走后上一个角色发送失败，附件和草稿各归原位',
      (tester) async {
        final home = Directory.systemTemp.createTempSync('ondra-picker-');
        final previousConfig = debugProfileConfigFileOverride;
        debugProfileConfigFileOverride = '${home.path}/cordis.patch.yml';
        addTearDown(() {
          debugProfileConfigFileOverride = previousConfig;
          home.deleteSync(recursive: true);
        });
        final saved = chatClient;
        final loader = relationshipLoader;
        relationshipLoader = () async => null;
        Notifier.probe = NotifierProbe();
        final connection = _DropConnection();
        final a = ChatClient(
          transport: connection,
          history: MemoryChatHistoryStore(),
        );
        final others = [
          for (var i = 0; i < 4; i++)
            ChatClient(history: MemoryChatHistoryStore()),
        ];
        addTearDown(() {
          foregroundChat.value = saved;
          relationshipLoader = loader;
          Notifier.probe = null;
          a.dispose();
          for (final client in others) {
            client.dispose();
          }
        });
        a.attach(const ChatAttachment(path: '/one.txt', name: 'one.txt'));
        foregroundChat.value = a;
        await tester.pumpWidget(
          MaterialApp(
            theme: ondraTheme(Brightness.light),
            home: const Scaffold(
              body: SizedBox(width: 280, child: OndraAmbientRail()),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final field = find.byType(TextField);
        String draft() => tester.widget<TextField>(field).controller!.text;
        await tester.enterText(field, '石榴');
        a.updatingPersona = true;
        await tester.testTextInput.receiveAction(TextInputAction.send);
        await tester.pump();
        expect(draft(), '石榴');
        expect(a.attachments.single.name, 'one.txt');
        a.updatingPersona = false;
        await tester.tap(find.byTooltip('发送'));
        await tester.pump();
        expect(a.busy, isTrue);
        for (final (i, client) in others.indexed) {
          foregroundChat.value = client;
          await tester.pump();
          expect(draft(), isEmpty);
          expect(client.attachments, isEmpty);
          await tester.enterText(field, '春雨-$i');
        }
        // 原角色还在等连发结束，切走后也应只发一次。
        expect(connection.attempts, isEmpty);
        await tester.pump(ReplyWait.brief.quiet);
        expect(connection.attempts, ['石榴']);
        if (earlyReturn) {
          foregroundChat.value = a;
          await tester.pump();
          expect(draft(), isEmpty);
        }
        connection.drop.complete();
        await tester.pumpAndSettle();
        expect(a.busy, isFalse);
        if (!earlyReturn) {
          expect(draft(), '春雨-3');
          foregroundChat.value = a;
          await tester.pumpAndSettle();
        }
        expect(draft(), '石榴');
        expect(a.attachments.single.name, 'one.txt');
        for (final (i, client) in others.indexed) {
          foregroundChat.value = client;
          await tester.pumpAndSettle();
          expect(draft(), '春雨-$i');
          expect(find.text('one.txt'), findsNothing);
        }
      },
      variant: desktopFormFactor,
    );
  }
}
