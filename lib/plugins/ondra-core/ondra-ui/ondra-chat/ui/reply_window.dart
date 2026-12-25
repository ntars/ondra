import 'dart:async';

import '../../ondra-settings/ui/profile_config.dart';

/// The composer passes this policy only for interactive submissions. Programmatic
/// prompts (maintenance checks, probes) do not wait for someone to finish typing.
enum ReplyWait {
  immediate(Duration.zero, Duration.zero),
  brief(Duration(seconds: 2), Duration(seconds: 10)),
  patient(Duration(seconds: 5), Duration(seconds: 15));

  const ReplyWait(this.quiet, this.maximum);
  final Duration quiet;
  final Duration maximum;

  static ReplyWait read() {
    final key =
        readPluginConfigField('ondra-rhythm', 'replyWait') ??
        readPluginConfigField('ondra-rhythm', 'reply-wait');
    return values.where((value) => value.name == key).firstOrNull ?? brief;
  }
}

/// One pending batch, owned by one ChatClient. Its clock runs even while the
/// previous reply is being delivered. A keystroke carries no draft content.
class ReplyWindow {
  ReplyWindow(this.wait) {
    if (wait == ReplyWait.immediate) return;
    _deadline = Timer(wait.maximum, close);
    activity();
  }

  final ReplyWait wait;
  Timer? _deadline;
  Timer? _quiet;
  Completer<void>? _release;

  Future<void>? get waiting => _release?.future;

  void activity() {
    if (_deadline == null) return;
    _release ??= Completer<void>();
    _quiet?.cancel();
    _quiet = Timer(wait.quiet, _ready);
  }

  void _ready() {
    _release?.complete();
    _release = null;
  }

  void close() {
    _deadline?.cancel();
    _deadline = null;
    _quiet?.cancel();
    _ready();
  }
}
