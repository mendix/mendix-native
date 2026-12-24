package com.mendix.mendixnative.react.fs

import android.content.Context
import android.os.Build
import android.util.Log
import androidx.security.crypto.EncryptedFile
import com.fasterxml.jackson.databind.JsonMappingException
import com.fasterxml.jackson.databind.ObjectMapper
import com.mendix.mendixnative.encryption.getMasterKey
import java.io.*
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.security.GeneralSecurityException
import java.util.*
import java.util.zip.ZipException
import java.util.zip.ZipFile

val FILE_ENCRYPTION_SCHEME = EncryptedFile.FileEncryptionScheme.AES256_GCM_HKDF_4KB

private const val TAG = "FileBackend"
private const val FINALIZE_TMP_DIR = ".finalize-tmp"

class FileBackend(val context: Context) {
  private var encryptionEnabled = false

  fun setEncryptionEnabled(encryptionEnabled: Boolean) {
    this.encryptionEnabled = encryptionEnabled
  }

  @Throws(IOException::class)
  fun save(data: ByteArray, filePath: String) {

    if (this.encryptionEnabled && !isOfflineFile(filePath)) {
      val isOverride = exists(filePath)
      val outputFilePath = if (isOverride) getTempFilePath(filePath) else filePath

      getEncryptedFileOutputStream(outputFilePath).apply {
        write(data)
        flush()
        close()
      }

      if (isOverride) {
        moveFile(outputFilePath, filePath)
      }
    } else {
      getUnencryptedFileOutputStream(data, filePath)
    }
  }

  @Throws(IOException::class)
  fun read(filePath: String): ByteArray {
    return try {
      if (this.encryptionEnabled) {
        readAsEncryptedFile(filePath)
      } else {
        readAsUnencryptedFile(filePath)
      }
    } catch (_: IOException) {
      readAsUnencryptedFile(filePath)
    }
  }

  @Throws(IOException::class, GeneralSecurityException::class)
  private fun getEncryptedFileOutputStream(filePath: String): FileOutputStream {
    val file = File(filePath)
    val encryptedFile = EncryptedFile.Builder(
      this.context,
      file,
      getMasterKey(this.context),
      FILE_ENCRYPTION_SCHEME
    ).build()

    if (file.exists()) {
      file.delete()
    }

    file.parentFile?.mkdirs()

    return encryptedFile.openFileOutput()
  }

  private fun getUnencryptedFileOutputStream(data: ByteArray, filePath: String) {
    File(filePath).parentFile?.mkdirs()
    FileOutputStream(filePath).use { outputStream -> outputStream.write(data) }
  }


  @Throws(IOException::class, GeneralSecurityException::class)
  fun getFileInputStream(filePath: String): InputStream {
    val file = File(filePath)
    val encryptedFile = EncryptedFile.Builder(
      context,
      file,
      getMasterKey(context),
      FILE_ENCRYPTION_SCHEME
    ).build()
    return encryptedFile.openFileInput()
  }

  @Throws(IOException::class)
  fun moveFile(filePath: String, newPath: String) {
    val src = File(filePath)
    val dest = File(newPath)
    if (encryptionEnabled || !moveFileByRename(src, dest)) {
      val data = read(filePath)
      dest.parentFile?.mkdirs()
      FileOutputStream(newPath).use { outputStream ->
        outputStream.write(data)
        File(filePath).delete()
      }
    }
  }

  fun deleteFile(filePath: String) {
    delete(File(filePath))
  }

  fun deleteDirectory(directoryPath: String) {
    deleteDirectory(File(directoryPath))
  }

  fun list(dirPath: String): Array<String> {
    val directory = File(dirPath)
    return directory.list() ?: emptyArray()
  }

  @Throws(IOException::class)
  fun getFileSize(filePath: String): Long {
    val file = File(filePath)
    if (!file.exists()) {
      throw FileNotFoundException("File does not exist")
    }
    if (!file.isFile) {
      throw IOException("Path is not a file")
    }
    return file.length()
  }

  /**
   * Writes [data] at [offset], creating the file when missing. Throws
   * [ChunkOffsetOutOfRangeException] when [offset] is past the current end of the file (a missing
   * file has size 0), so a stale resume offset can't leave a zero-filled gap.
   */
  @Throws(IOException::class)
  fun writeChunk(data: ByteArray, filePath: String, offset: Long) {
    val file = File(filePath)
    if (file.isDirectory) {
      throw IOException("Path is a directory")
    }
    val currentSize = file.length() // 0 when the file does not exist
    if (offset > currentSize) {
      throw ChunkOffsetOutOfRangeException(offset, currentSize)
    }
    file.parentFile?.mkdirs()

    RandomAccessFile(file, "rw").use { raf ->
      raf.seek(offset)
      raf.write(data)
    }
  }

  /** Truncates a file written via [writeChunk] to exactly [length] bytes. */
  @Throws(IOException::class)
  fun truncateChunkedFile(filePath: String, length: Long) {
    RandomAccessFile(File(filePath), "rw").use { it.setLength(length) }
  }

  /**
   * Moves a chunked (plaintext) file to [destinationPath], replacing an existing destination.
   * When encryption is enabled (same rule as [save]) the content is streamed into an
   * [EncryptedFile] and then swapped into place, see [commitEncrypted].
   */
  @Throws(IOException::class, GeneralSecurityException::class)
  fun commitChunkedFile(filePath: String, destinationPath: String) {
    val src = File(filePath)
    val dest = File(destinationPath)

    if (this.encryptionEnabled && !isOfflineFile(destinationPath)) {
      commitEncrypted(src, dest, ::getEncryptedFileOutputStream)
    } else {
      dest.parentFile?.mkdirs()
      Files.move(src.toPath(), dest.toPath(), StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE)
    }
  }

  /**
   * Encrypts [src] into [dest] without ever exposing a partial [dest]: the ciphertext is written
   * to a temp file with the same name as [dest] (Jetpack [EncryptedFile] binds only the file name
   * as associated data, so it stays decryptable after the rename) in a sibling directory on the
   * same filesystem, then atomically moved over [dest]. On failure [src] and any existing [dest]
   * are left untouched.
   *
   * [openOutput] must open an encrypting stream for the given path, replacing a stale file there.
   */
  @Throws(IOException::class, GeneralSecurityException::class)
  internal fun commitEncrypted(src: File, dest: File, openOutput: (String) -> OutputStream) {
    val tmpDir = File(dest.absoluteFile.parentFile, FINALIZE_TMP_DIR)
    val tmp = File(tmpDir, dest.name)

    try {
      // Remove a leftover from an earlier killed run: EncryptedFile refuses to open an existing file.
      tmp.delete()
      openOutput(tmp.path).use { out ->
        FileInputStream(src).use { input -> input.copyTo(out) }
      }
      Files.move(
        tmp.toPath(),
        dest.toPath(),
        StandardCopyOption.REPLACE_EXISTING,
        StandardCopyOption.ATOMIC_MOVE
      )
    } catch (e: Exception) {
      tmp.delete()
      throw e
    } finally {
      // Only removes the directory when it is empty.
      tmpDir.delete()
    }

    removeConsumedSource(src)
  }

  /** Deletes [src]; if that fails, empties it so no plaintext copy remains. */
  internal fun removeConsumedSource(src: File) {
    if (src.delete()) return
    Log.w(TAG, "Failed to delete chunked source file after encrypting it")
    try {
      RandomAccessFile(src, "rw").use { it.setLength(0) }
    } catch (e: IOException) {
      Log.w(TAG, "Failed to truncate chunked source file after encrypting it", e)
    }
  }

  fun exists(filePath: String): Boolean {
    return File(filePath).exists()
  }

  fun isDirectory(filePath: String): Boolean {
    return File(filePath).isDirectory
  }

  fun copyAssetToPath(context: Context, assetName: String, toFilePath: String) {
    context.assets.open(assetName).let { inputStream ->
      val outFile = File(toFilePath)
      outFile.parentFile.let { parent ->
        parent?.mkdirs()
      }
      val out = FileOutputStream(outFile)
      val buffer = ByteArray(1024)
      var read: Int
      while (inputStream.read(buffer).also { read = it } != -1) {
        out.write(buffer, 0, read)
      }
      inputStream.close()
      out.flush()
      out.close()
    }
  }

  fun unzip(zipPath: File, directory: File) {
    unzip(zipPath.absolutePath, directory.absolutePath)
  }

  fun unzip(zipPath: String, directory: String) {
    val root = File(directory).canonicalFile
    ZipFile(zipPath).use { zip ->
      // Resolve every entry before writing anything, so an archive with an entry escaping the
      // target directory (Zip Slip) is rejected as a whole.
      val entries = zip.entries().asSequence().map { zipEntry ->
        val file = File(root, zipEntry.name).canonicalFile
        if (file != root && !file.path.startsWith(root.path + File.separator)) {
          throw ZipException("Zip entry ${zipEntry.name} is outside of the target directory")
        }
        zipEntry to file
      }.toList()

      entries.forEach { (zipEntry, file) ->
        if (zipEntry.isDirectory) {
          file.mkdirs()
          return@forEach
        }
        file.parentFile?.run { mkdirs() }
        zip.getInputStream(zipEntry).use { input ->
          file.outputStream().use { output ->
            input.copyTo(output)
          }
        }
      }
    }
  }

  @Throws(JsonMappingException::class, IOException::class)
  fun writeJson(map: HashMap<String, Any>, filepath: String) {
    val bytes =
      ObjectMapper().writerWithDefaultPrettyPrinter().writeValueAsBytes(map)
    save(bytes, filepath)
  }

  fun writeUnencryptedJson(map: HashMap<String, Any>, filepath: String) {
    val bytes =
      ObjectMapper().writerWithDefaultPrettyPrinter().writeValueAsBytes(map)
    getUnencryptedFileOutputStream(bytes, filepath)
  }


  fun moveDirectory(
    src: String,
    dst: String,
  ): Boolean {
    return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
      val dstFile = File(dst)
      dstFile.parentFile?.mkdirs()
      try {
        Files.move(
          File(src).toPath(),
          dstFile.toPath(),
          StandardCopyOption.REPLACE_EXISTING
        )
        true
      } catch (e: Exception) {
        e.printStackTrace()
        false
      }
    } else {
      val directory = File(src)
      require(directory.isDirectory) { return false }
      val files = collectFilesInDirectory(directory).reversed()
      files.forEach {
        if (!it.isDirectory) {
          val filePath = it.absolutePath
          val toFilePath = filePath.replace(src, dst)
          moveFile(filePath, toFilePath)
        }
      }
      deleteDirectory(src)
      true
    }
  }

  fun deleteDirectory(directory: File) {
    if (!directory.isDirectory) return
    val files = collectFilesInDirectory(directory).toList().reversed()
    files.forEach { it.delete() }
  }

  private fun collectFilesInDirectory(directory: File): Array<File> =
    require(directory.isDirectory).let {
      arrayOf(directory).apply {
        for (file in directory.listFiles() ?: emptyArray<File>()) {
          if (file.isDirectory) this.plus(collectFilesInDirectory(file))
          else this.plus(file)
        }
      }
    }

  private fun moveFileByRename(src: File, dest: File): Boolean {
    return try {
      require(src.exists() && src.isFile)
      dest.parentFile?.mkdirs()
      src.renameTo(dest)
    } catch (e: java.lang.Exception) {
      e.printStackTrace()
      false
    }
  }

  private fun delete(file: File) {
    file.delete()
  }

  @Throws(IOException::class)
  private fun readAsEncryptedFile(filePath: String): ByteArray {
    val inputStream = getFileInputStream(filePath)
    return inputStream.readBytes()
  }

  @Throws(IOException::class)
  fun readAsUnencryptedFile(filePath: String): ByteArray {
    val inputStream = File(filePath).inputStream()
    return inputStream.readBytes()
  }

  private fun getTempFilePath(filePath: String): String {
    return filePath + "temp"
  }

  private fun isOfflineFile(filePath: String): Boolean {
    return filePath.contains("GUID")
  }

}
