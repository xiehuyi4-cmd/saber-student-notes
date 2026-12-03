package com.adilhanney.saber.formula

import android.content.Context
import java.io.File
import java.net.URL
import java.security.MessageDigest

/** Downloads independently licensed model assets only after explicit user action. */
object FormulaModelFiles {
    private val files = listOf(
        Triple("encoder.onnx", "formula_encoder.onnx", "c2c55f14e8d3bc892c7f86ec9b237e54f46997300550a5c76501c54b7344b6dd"),
        Triple("decoder.onnx", "formula_decoder.onnx", "ab11c1ceb4cb58b044be89b77c71eb32fcbc53ff1ddfc136c51444b002bdb2a9"),
        Triple("vocab.json", "formula_vocab.json", "73653abb6993d5f2451501c804fb66671c05f86b4165bbe10cb3ef6ef96ec92c"),
        Triple("meta.json", "formula_meta.json", "2ad149afaa9f3872f872e1d4bf9560dfb67be21d08d69ec1a0fa05441cff7541"),
    )
    private const val base = "https://github.com/Cyletix/CyIME/releases/download/models/formula-handwriting-v1-"
    private fun sha(file: File): String {
        val digest = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { input ->
            val buffer = ByteArray(65536)
            while (true) { val n = input.read(buffer); if (n < 0) break; digest.update(buffer, 0, n) }
        }
        return digest.digest().joinToString("") { "%02x".format(it) }
    }
    fun available(context: Context): Boolean {
        val dir = FormulaRecognizer.dir(context)
        return files.all { (_, name, hash) -> File(dir, name).let { it.isFile && sha(it) == hash } }
    }
    @Synchronized fun download(context: Context) {
        val dir = FormulaRecognizer.dir(context)
        check(dir.exists() || dir.mkdirs())
        for ((remote, name, hash) in files) {
            val destination = File(dir, name)
            if (destination.isFile && sha(destination) == hash) continue
            val temp = File(dir, "$name.download")
            try {
                val connection = URL(base + remote).openConnection().apply { connectTimeout = 30000; readTimeout = 120000 }
                connection.getInputStream().use { source -> temp.outputStream().use { source.copyTo(it) } }
                check(sha(temp) == hash) { "Model checksum mismatch" }
                check(!destination.exists() || destination.delete())
                check(temp.renameTo(destination))
            } finally { temp.delete() }
        }
    }
}
