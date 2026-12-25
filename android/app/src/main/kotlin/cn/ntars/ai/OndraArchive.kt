package cn.ntars.ai

import java.io.File
import java.io.IOException
import java.util.zip.CRC32
import java.util.zip.ZipFile

internal object OndraArchive {
    const val MAX_MB = 256

    // Export checks the ZIP directory only. Import also verifies streamed sizes and CRC
    // while extracting into a new private directory.
    fun check(file: File, root: File? = null) {
        require(file.length() <= MAX_MB * 1024L * 1024) { "压缩包不能超过 $MAX_MB MB" }
        if (root != null && !root.mkdir()) throw IOException()
        val seen = mutableSetOf<String>()
        val buffer = ByteArray(65536)
        var remaining = 512L * 1024 * 1024
        ZipFile(file).use { zip ->
            require(zip.size() in 1..16384) { "压缩包为空或文件过多" }
            for (entry in zip.entries()) {
                val name = entry.name.removeSuffix("/")
                require(name.length in 1..1024 && !name.contains('\\') && !name.contains(':') &&
                    name.none { it.isISOControl() } && seen.add(name.lowercase()) &&
                    name.split('/').all { it.isNotBlank() && it != "." && it != ".." }) {
                    "压缩包包含无效或重复的路径"
                }
                require(entry.size in 0L..remaining) { "解压后不能超过 512 MB" }
                if (root == null) {
                    remaining -= entry.size
                    continue
                }
                val target = File(root, name)
                require(target.canonicalFile.startsWith(root.canonicalFile)) { "无效的文件路径" }
                if (entry.isDirectory) {
                    if (!target.isDirectory && !target.mkdirs()) throw IOException()
                    continue
                }
                target.parentFile?.mkdirs()
                if (!target.createNewFile()) throw IOException()
                val crc = CRC32()
                zip.getInputStream(entry).use { input ->
                    target.outputStream().use { output ->
                        while (true) {
                            val count = input.read(buffer)
                            if (count < 0) break
                            remaining -= count
                            require(remaining >= 0) { "解压后不能超过 512 MB" }
                            crc.update(buffer, 0, count)
                            output.write(buffer, 0, count)
                        }
                    }
                }
                require(target.length() == entry.size && crc.value == entry.crc) { "压缩包校验失败" }
            }
        }
    }
}
