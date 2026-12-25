package cn.ntars.ai

import android.database.Cursor
import android.database.sqlite.SQLiteDatabase
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/** 状态和关系只读查询。复用内核的库，不创建文件，不持有跨备份还原的连接。 */
internal class OndraReadings(private val dataDir: String) : MethodChannel.MethodCallHandler {
    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "select") {
            result.notImplemented()
            return
        }
        try {
            val file = File(requireNotNull(call.argument<String>("path"))).canonicalFile
            val sql = requireNotNull(call.argument<String>("sql"))
            require(file.path.startsWith(File(dataDir).canonicalPath + File.separator))
            require(file.isFile && sql.startsWith("select ", ignoreCase = true))
            val flags = SQLiteDatabase.OPEN_READONLY or SQLiteDatabase.NO_LOCALIZED_COLLATORS
            // 默认损坏处理器会删除数据库。读数失败只能交回前端降级，不能修复或删除。
            val rows = SQLiteDatabase.openDatabase(file.path, null, flags) { _ -> }.use { db ->
                db.rawQuery(sql, null).use { cursor ->
                    val columns = cursor.columnNames
                    val records = mutableListOf<Map<String, Any?>>()
                    while (cursor.moveToNext()) {
                        records.add(columns.indices.associate { index ->
                            columns[index] to when (cursor.getType(index)) {
                                Cursor.FIELD_TYPE_NULL -> null
                                Cursor.FIELD_TYPE_INTEGER -> cursor.getLong(index)
                                Cursor.FIELD_TYPE_FLOAT -> cursor.getDouble(index)
                                Cursor.FIELD_TYPE_BLOB -> cursor.getBlob(index)
                                else -> cursor.getString(index)
                            }
                        })
                    }
                    records
                }
            }
            result.success(rows)
        } catch (_: Exception) {
            // 低版本系统的 SQLite 可能不支持内核视图所需的 JSON 函数。
            result.error("read-unavailable", "SQLite reading unavailable", null)
        }
    }
}
