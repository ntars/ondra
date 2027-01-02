package cn.ntars.ai

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.view.WindowManager
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.Locale

/**
 * 原生能力通道全集。每个通道对应 Dart 侧一个 *_io.dart 的抽象：
 *
 * - ondra/native        内核运行时位置（libnode.so 的 nativeLibraryDir）
 * - ondra/avatar        换头像：读取系统选中的图片，交给 Flutter 取景并确认
 * - ondra/notify        系统通知（API 33+ 需要 POST_NOTIFICATIONS 运行时授权）
 * - ondra/platform      应用信息、阻止空闲睡眠（FLAG_KEEP_SCREEN_ON）
 *
 * 通道名与 Dart 侧 *_io.dart 的常量一一对应，改一边必须改另一边。
 */
class MainActivity : FlutterActivity() {
    private val documents by lazy { OndraDocuments(this) }
    private var notificationPermissionCallback: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ondra/documents")
            .setMethodCallHandler(documents)
        documents.pruneExpired()

        // ── 内嵌浏览器（安卓系统 WebView，与 macOS WKWebView 同协议）────
        flutterEngine.platformViewsController.registry
            .registerViewFactory("ondra/webview", OndraWebViewFactory(flutterEngine.dartExecutor.binaryMessenger))

        // ── 内核运行时通道 ──────────────────────────────────────────────
        // node 二进制伪装成 libnode.so 放在 jniLibs 里，安装后被系统提取
        // 到 nativeLibraryDir——那是安卓 10+ 上唯一允许 exec 的应用位置
        // （数据目录被 W^X 禁了）。Dart 侧从这里拿启动路径。
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "ondra/native",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                // BlueStacks（Android 13 x86_64 宿主）把 ARM 原生库放在
                // lib/arm64 而不是 lib/arm64-v8a；nativeLibraryDir 实际指向
                // 后者的空目录。内核解释器是 arm64，显式纠正到真实目录。
                "nativeLibraryDir" -> {
                    val reported = applicationInfo.nativeLibraryDir
                    // 只在模拟器把 arm64 库放进 lib/arm64、而系统报告的
                    // lib/arm64-v8a 为空时才纠正；真实设备通常以报告目录
                    // 为准，无条件改写会导致找不到 libnode.so。
                    val alternate = reported.replace(
                        "lib/arm64-v8a", "lib/arm64", ignoreCase = true,
                    )
                    val actual = when {
                        alternate != reported &&
                            !File(reported, "libnode.so").exists() &&
                            File(alternate, "libnode.so").exists() -> alternate
                        else -> reported
                    }
                    result.success(actual)
                }
                else -> result.notImplemented()
            }
        }

        // ── 原生 assets 读取通道 ────────────────────────────────────────
        // Flutter 的 rootBundle 只映射 flutter_assets/，安卓内核闭包则是
        // 按原生 asset 打进 APK 根的 assets/ondra-dsh.zip。不在 pubspec
        // 声明它，避免桌面/Web 构建多打一份 15MB；用 AssetManager 读取。
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        // 状态面板沿用原有视图与 SELECT，在独立的串行队列上读取。
        MethodChannel(messenger, "ondra/readings", io.flutter.plugin.common.StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue()).setMethodCallHandler(OndraReadings(applicationInfo.dataDir))

        MethodChannel(messenger, "ondra/assets", io.flutter.plugin.common.StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue()).setMethodCallHandler { call, result ->
            if (call.method != "read") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val name = call.arguments as? String
            if (name.isNullOrEmpty() || name.contains("..")) {
                result.error("invalid-name", "asset name must be relative", null)
                return@setMethodCallHandler
            }
            try {
                // ZIP 已在 Gradle 里排除压缩；按字节流整块交给 Dart，避免
                // 猜测 /proc/self/fd 的编号（Kotlin 属性返回的是对象）。
                assets.open(name).use { input ->
                    val output = ByteArrayOutputStream()
                    val buffer = ByteArray(64 * 1024)
                    while (true) {
                        val count = input.read(buffer)
                        if (count < 0) break
                        output.write(buffer, 0, count)
                    }
                    result.success(output.toByteArray())
                }
            } catch (e: Exception) {
                result.error("asset-read-failed", e.message, null)
            }
        }

        // ── 头像通道 ────────────────────────────────────────────────────
        // 原生不写入头像，只在临时授权有效时读取所选内容。
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "ondra/avatar",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "pickImage" -> pickAvatarImage(call.argument<String>("directory"), result)
                else -> result.notImplemented()
            }
        }

        // ── 系统通知通道 ────────────────────────────────────────────────
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "ondra/notify",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "show" -> showNotification(call.arguments, result)
                "supported" -> result.success(true)
                else -> result.notImplemented()
            }
        }

        // ── 权限查询 / 跳转 ─────────────────────────────────────────────
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "ondra/permissions",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                // Android 没有持久的屏幕录制授权：MediaProjection 每次使用都要用户确认。
                "screenCapture" -> result.success(null)
                "notifications" ->
                    result.success(NotificationManagerCompat.from(this).areNotificationsEnabled())
                "openSettings" -> {
                    val id = call.arguments as? String
                    if (id != "notifications") {
                        result.notImplemented()
                    } else {
                        openNotificationSettings()
                        result.success(true)
                    }
                }
                else -> result.notImplemented()
            }
        }

        // ── 阻止睡眠通道 ────────────────────────────────────────────────
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "ondra/platform",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "openAppSettings" -> {
                    val intent = Intent(
                        Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                        Uri.fromParts("package", packageName, null),
                    )
                    try {
                        startActivity(intent)
                        result.success(true)
                    } catch (_: ActivityNotFoundException) {
                        result.success(false)
                    } catch (_: SecurityException) {
                        result.success(false)
                    }
                }
                // FLAG_KEEP_SCREEN_ON 只在窗口可见时生效，不需要权限，
                // 也从不失效——离开前台系统自动恢复正常睡眠策略。
                "beginPreventSleep" -> {
                    window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    result.success(true)
                }
                "endPreventSleep" -> {
                    window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        // ── 语音通道（系统 TTS，与 macOS 的 ondra/speech 同协议）──────────
        setupSpeech(flutterEngine.dartExecutor.binaryMessenger)
    }

    // ── 语音：系统 TTS（零成本、离线、不要 key）────────────────────────
    //
    // 与 macOS 的 SpeechBridge.swift 同协议、同事件名：
    //   speak / stop / voices / isSpeaking  ← 四个命令
    //   onSpeech {event: start|range|finish|cancel}  → 事件流
    //
    // **口型时钟**：安卓的 `onRangeStart` 与 macOS 的
    // `willSpeakRangeOfSpeechString` 语义相同——「马上要念这一段了」。
    // 所以 Dart 侧的 MouthPulse 两端通用，不需要按平台分叉。
    //
    // ⚠ `onRangeStart` 是 API 26 加的。minSdk 24 的两档设备上它不会被回调，
    //   结果是「有声音、没口型」——可接受的不完整，不是错。

    private var tts: TextToSpeech? = null
    private var ttsReady = false
    private var ttsChannel: MethodChannel? = null
    private var speechText = ""
    private var utteranceSeq = 0

    private fun setupSpeech(messenger: BinaryMessenger) {
        val channel = MethodChannel(messenger, "ondra/speech")
        ttsChannel = channel
        val engine = TextToSpeech(this) { status ->
            ttsReady = status == TextToSpeech.SUCCESS
        }
        tts = engine
        engine.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
            override fun onStart(utteranceId: String?) {
                emitSpeech(mapOf("event" to "start", "text" to speechText))
            }

            // 口型时钟：start/end 是这条 utterance 里的字符区间。
            override fun onRangeStart(utteranceId: String?, start: Int, end: Int, frame: Int) {
                val word = try {
                    speechText.substring(start.coerceAtLeast(0), end.coerceAtMost(speechText.length))
                } catch (e: Exception) {
                    ""
                }
                emitSpeech(
                    mapOf(
                        "event" to "range",
                        "text" to word,
                        "location" to start,
                        "length" to (end - start),
                    )
                )
            }

            override fun onDone(utteranceId: String?) {
                emitSpeech(mapOf("event" to "finish", "text" to speechText))
            }

            // @Deprecated 的重载必须实现（抽象），走同一条路径。
            @Deprecated("Deprecated in Java")
            override fun onError(utteranceId: String?) {
                emitSpeech(mapOf("event" to "cancel", "text" to speechText))
            }

            override fun onError(utteranceId: String?, errorCode: Int) {
                emitSpeech(mapOf("event" to "cancel", "text" to speechText))
            }
        })

        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "speak" -> {
                    val args = call.arguments as? Map<*, *>
                    val text = (args?.get("text") as? String)?.trim().orEmpty()
                    if (text.isEmpty()) {
                        result.success(false)
                        return@setMethodCallHandler
                    }
                    if (!ttsReady) {
                        // 引擎还在初始化（冷启动第一句常撞上）。如实返回 false，
                        // 让 Dart 侧决定是否重试——静默排队会让「说了没声音」更难查。
                        result.success(false)
                        return@setMethodCallHandler
                    }
                    val voiceId = args?.get("voice") as? String
                    val rate = (args?.get("rate") as? Double)?.toFloat() ?: 0.5f
                    speechText = text
                    // 中文文本落到英文语音上会念出字母——按文本自己挑语言。
                    engine.language = pickLocale(text)
                    if (!voiceId.isNullOrEmpty()) {
                        engine.voices?.firstOrNull { it.name == voiceId }?.let { engine.voice = it }
                    }
                    // 系统 rate 是 0.1–1.0 的抽象值；安卓这里是「相对正常语速的倍率」，
                    // 用同一区间映射，Dart 侧不用分平台传参。
                    engine.setSpeechRate(rate.coerceIn(0.1f, 1.0f))
                    utteranceSeq += 1
                    val ok = engine.speak(text, TextToSpeech.QUEUE_FLUSH, null, "ondra-$utteranceSeq") ==
                        TextToSpeech.SUCCESS
                    result.success(ok)
                }
                "stop" -> {
                    val was = engine.isSpeaking
                    engine.stop()
                    result.success(was)
                }
                "voices" -> {
                    val list = engine.voices?.map {
                        mapOf(
                            "id" to it.name,
                            "name" to it.name,
                            "language" to it.locale.toLanguageTag(),
                        )
                    } ?: emptyList<Map<String, String>>()
                    result.success(list)
                }
                "isSpeaking" -> result.success(engine.isSpeaking)
                else -> result.notImplemented()
            }
        }
    }

    /// 有汉字 → 中文，有假名 → 日文，否则英文。与 macOS 侧同规则。
    private fun pickLocale(text: String): Locale {
        for (ch in text) {
            val code = ch.code
            if (code in 0x4E00..0x9FFF || code in 0x3400..0x4DBF) return Locale.CHINA
            if (code in 0x3040..0x30FF) return Locale.JAPAN
        }
        return Locale.US
    }

    private fun emitSpeech(event: Map<String, Any>) {
        runOnUiThread { ttsChannel?.invokeMethod("onSpeech", event) }
    }

    override fun onDestroy() {
        pendingAvatarResult?.error("avatar", "选图已中断，请重试", null)
        pendingAvatarResult = null
        tts?.stop()
        tts?.shutdown()
        tts = null
        super.onDestroy()
    }

    // ── 头像：只读系统授权的单张图片，不跨 Activity 恢复未确认的编辑 ────

    private var pendingAvatarResult: MethodChannel.Result? = null
    private var avatarRequest = 0

    override fun onCreate(savedInstanceState: Bundle?) {
        avatarRequest = savedInstanceState?.getInt(AVATAR_REQUEST_KEY) ?: 0
        super.onCreate(savedInstanceState)
    }

    override fun onSaveInstanceState(outState: Bundle) {
        // 仅辨识旧回调，不持久化 URI、图像或待写入的路径。
        outState.putInt(AVATAR_REQUEST_KEY, avatarRequest)
        super.onSaveInstanceState(outState)
    }

    private fun pickAvatarImage(directory: String?, result: MethodChannel.Result) {
        if (pendingAvatarResult != null) {
            result.error("avatar", "正在选择头像", null)
            return
        }
        try {
            val root = File(requireNotNull(directory)).canonicalFile
            require(root.name == ".ondra" && root.startsWith(dataDir.canonicalFile))
            val intent = Intent(Intent.ACTION_GET_CONTENT).apply {
                type = "image/*"
                addCategory(Intent.CATEGORY_OPENABLE)
            }
            pendingAvatarResult = result
            avatarRequest = if (avatarRequest in 4100 until 8191) avatarRequest + 1 else 4100
            startActivityForResult(Intent.createChooser(intent, "选择头像图片"), avatarRequest)
        } catch (_: Exception) {
            pendingAvatarResult = null
            result.error("avatar", "无法打开选图，请重试", null)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == OndraDocuments.REQUEST) {
            documents.finish(resultCode, data)
            return
        }
        if (avatarRequest == 0 || requestCode != avatarRequest) return
        val result = pendingAvatarResult
        if (result == null) {
            if (resultCode == RESULT_OK) {
                android.widget.Toast.makeText(this, "选图已中断，请重试", android.widget.Toast.LENGTH_SHORT).show()
            }
            return
        }
        if (resultCode == RESULT_CANCELED) {
            pendingAvatarResult = null
            result.success(null)
            return
        }
        val uri = data?.data ?: data?.clipData?.takeIf { it.itemCount == 1 }?.getItemAt(0)?.uri
        if (resultCode != RESULT_OK || uri == null || uri.scheme != "content") {
            pendingAvatarResult = null
            result.error("avatar", "无法读取所选图片", null)
            return
        }
        // 只在线程中读取压缩数据，不在 UI 线程展开整张相片或保留临时副本。
        val resolver = applicationContext.contentResolver
        Thread {
            var tooLarge = false
            val bytes = try {
                resolver.openInputStream(uri)?.use { input ->
                    val output = ByteArrayOutputStream()
                    val buffer = ByteArray(64 * 1024)
                    while (true) {
                        val count = input.read(buffer)
                        if (count < 0) break
                        tooLarge = output.size() + count > 16 * 1024 * 1024
                        require(count > 0 && !tooLarge)
                        output.write(buffer, 0, count)
                    }
                    output.toByteArray()
                }
            } catch (_: Exception) {
                null
            }
            runOnUiThread {
                if (pendingAvatarResult !== result) return@runOnUiThread
                pendingAvatarResult = null
                if (tooLarge) {
                    result.error("avatar_size", "图片超过 16 MB", null)
                } else if (bytes == null || bytes.isEmpty()) {
                    result.error("avatar", "无法读取所选图片", null)
                } else {
                    result.success(bytes)
                }
            }
        }.start()
    }

    // ── 系统通知 ────────────────────────────────────────────────────────

    private fun openNotificationSettings() {
        val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(
                Settings.EXTRA_APP_PACKAGE,
                packageName,
            )
        } else {
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).setData(
                Uri.parse("package:$packageName")
            )
        }
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        startActivity(intent)
    }

    private fun showNotification(args: Any?, result: MethodChannel.Result) {
        val map = args as? Map<*, *>
        val title = map?.get("title") as? String ?: ""
        val body = map?.get("body") as? String ?: ""
        val sound = map?.get("sound") as? Boolean ?: true

        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL_ID, "任务提醒", NotificationManager.IMPORTANCE_DEFAULT),
            )
        }
        // 回复通知不能反复打断聊天。已拒绝时交给系统设置管理，后续授权
        // 后会直接走下面的发送分支。并发回复也不能覆盖待处理的回调。
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS)
            != PackageManager.PERMISSION_GRANTED
        ) {
            if (notificationPermissionCallback != null ||
                ActivityCompat.shouldShowRequestPermissionRationale(
                    this, Manifest.permission.POST_NOTIFICATIONS,
                )
            ) {
                result.error("notify", "通知权限未授予，通知不会显示", null)
                return
            }
            notificationPermissionCallback = result
            ActivityCompat.requestPermissions(
                this,
                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                REQUEST_NOTIFY_PERMISSION,
            )
            return
        }
        notifyNow(manager, title, body, sound)
        result.success(true)
    }

    private fun notifyNow(manager: NotificationManager, title: String, body: String, sound: Boolean) {
        val id = (System.currentTimeMillis() and 0x7FFFFFFF).toInt()
        val builder = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.ic_dialog_info)
            .setContentTitle(title)
            .setContentText(body)
            .setSilent(!sound)
            .setAutoCancel(true)
        manager.notify(id, builder.build())
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != REQUEST_NOTIFY_PERMISSION) return
        val result = notificationPermissionCallback
        notificationPermissionCallback = null
        if (result == null) return
        val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
        if (!granted) {
            result.error("notify", "通知权限未授予，通知不会显示", null)
            return
        }
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        notifyNow(manager, "空谷 Ondra", "通知已启用", true)
        result.success(true)
    }

    companion object {
        private const val AVATAR_REQUEST_KEY = "ondra.avatar.request"
        private const val REQUEST_NOTIFY_PERMISSION = 4002
        private const val CHANNEL_ID = "ondra_tasks"
    }
}
