package com.mendix.mendixnative.react.fs

import com.facebook.react.bridge.Arguments
import com.facebook.react.bridge.Promise
import com.facebook.react.bridge.ReactApplicationContext
import com.facebook.react.bridge.ReadableMap
import com.facebook.react.bridge.WritableMap
import com.facebook.react.bridge.WritableNativeArray
import com.facebook.react.bridge.WritableNativeMap
import com.facebook.react.modules.blob.BlobModule
import com.facebook.react.modules.blob.FileReaderModule
import com.fasterxml.jackson.core.JsonParseException
import com.fasterxml.jackson.core.type.TypeReference
import com.fasterxml.jackson.databind.JsonMappingException
import com.fasterxml.jackson.databind.ObjectMapper
import com.mendix.mendixnative.react.nativeModule
import java.io.File
import java.io.FileNotFoundException
import java.io.IOException
import java.security.GeneralSecurityException
import java.nio.charset.StandardCharsets
import java.util.Objects

class NativeFsModule(private val reactContext: ReactApplicationContext) {
  private val fileBackend: FileBackend = FileBackend(reactContext)
  private val filesDir: String = reactContext.filesDir.absolutePath
  private val cacheDir: String = reactContext.cacheDir.absolutePath
  private val allowedRoots: List<String> =
    listOf(reactContext.filesDir.canonicalPath, reactContext.cacheDir.canonicalPath)

  fun setEncryptionEnabled(encryptionEnabled: Boolean) {
    this.fileBackend.setEncryptionEnabled(encryptionEnabled)
  }

  fun save(blob: ReadableMap, filePath: String, promise: Promise) {
    val bytes = resolveBlobBytes(blob) ?: run {
      promise.reject(ERROR_INVALID_BLOB, "The specified blob is invalid")
      return
    }

    if (!saveBytes(bytes, filePath, promise)) return

    blob.getString("blobId")?.let { reactContext.nativeModule<BlobModule>(BlobModule.NAME)?.release(it) }
    promise.resolve(null)
  }

  fun read(filePath: String, promise: Promise) {
    try {
      promise.resolve(read(ensureWhiteListedPath(filePath)))
    } catch (_: FileNotFoundException) {
      promise.resolve(null)
    } catch (e: IOException) {
      e.printStackTrace()
      promise.reject(ERROR_READ_FAILED, "Failed reading file from disk")
    } catch (e: PathNotAccessibleException) {
      e.printStackTrace()
      promise.reject(INVALID_PATH, e)
    }
  }

  fun move(filePath: String, newPath: String, promise: Promise) {
    val fromPath: String?
    val toPath: String?

    try {
      fromPath = ensureWhiteListedPath(filePath)
      toPath = ensureWhiteListedPath(newPath)
    } catch (e: PathNotAccessibleException) {
      e.printStackTrace()
      promise.reject(INVALID_PATH, e)
      return
    }

    if (!fileBackend.exists(fromPath)) {
      promise.reject(ERROR_READ_FAILED, "File does not exist")
      return
    }

    try {
      if (fileBackend.isDirectory(fromPath)) {
        fileBackend.moveDirectory(fromPath, toPath)
      } else {
        fileBackend.moveFile(fromPath, toPath)
      }
      promise.resolve(null)
    } catch (e: IOException) {
      e.printStackTrace()
      promise.reject(ERROR_MOVE_FAILED, e)
    }
  }

  fun remove(filePath: String, promise: Promise) {
    try {
      val path = ensureWhiteListedPath(filePath)
      if (fileBackend.isDirectory(path)) {
        fileBackend.deleteDirectory(path)
      } else {
        fileBackend.deleteFile(path)
      }
      promise.resolve(null)
    } catch (e: PathNotAccessibleException) {
      e.printStackTrace()
      promise.reject(INVALID_PATH, e)
    }
  }

  fun list(dirPath: String, promise: Promise) {
    val result = WritableNativeArray()

    /*
     This is for backwards compatibility for a assumption/bug(?) in the client. The client assumes
     it can list any path without verifying its validity and expects to get an empty array back as it chains unconditionally.
    */
    val directory = File(dirPath)
    if (!directory.exists() || !directory.isDirectory()) {
      promise.resolve(result)
      return
    }

    try {
      for (file in Objects.requireNonNull(
        fileBackend.list(
          ensureWhiteListedPath(dirPath)
        )
      )) {
        result.pushString(file)
      }
      promise.resolve(result)
    } catch (e: PathNotAccessibleException) {
      e.printStackTrace()
      promise.reject(INVALID_PATH, e)
    } catch (e: Exception) {
      e.printStackTrace()
      promise.reject(e)
    }
  }

  fun readAsDataURL(filePath: String, promise: Promise) {
    try {
      val fileReaderModule =
        reactContext.nativeModule<FileReaderModule>(FileReaderModule.NAME)
      fileReaderModule!!.readAsDataURL(read(ensureWhiteListedPath(filePath)), promise)
    } catch (_: FileNotFoundException) {
      promise.resolve(null)
    } catch (e: IOException) {
      e.printStackTrace()
      promise.reject(ERROR_READ_FAILED, "Failed reading file from disk")
    } catch (e: PathNotAccessibleException) {
      e.printStackTrace()
      promise.reject(INVALID_PATH, e)
    }
  }

  fun readAsText(filePath: String, promise: Promise) {
    try {
      promise.resolve(String(fileBackend.read(ensureWhiteListedPath(filePath)), StandardCharsets.UTF_8))
    } catch (e: IOException) {
      promise.reject("no text", e)
    } catch (e: PathNotAccessibleException) {
      e.printStackTrace()
      promise.reject(INVALID_PATH, e)
    }
  }

  fun fileExists(filePath: String, promise: Promise) {
    try {
      promise.resolve(fileBackend.exists(ensureWhiteListedPath(filePath)))
    } catch (e: PathNotAccessibleException) {
      e.printStackTrace()
      promise.reject(INVALID_PATH, e)
    }
  }

  fun writeJson(data: ReadableMap, filepath: String, promise: Promise) {
    try {
      val map = data.toHashMap() as HashMap<String, Any>
      fileBackend.writeJson(map, ensureWhiteListedPath(filepath))
      promise.resolve(null)
    } catch (e: JsonMappingException) {
      e.printStackTrace()
      promise.reject(ERROR_SERIALIZATION_FAILED, "Failed to serialize JSON", e)
    } catch (e: IOException) {
      e.printStackTrace()
      promise.reject(ERROR_CACHE_FAILED, "Failed to write to disk", e)
    } catch (e: PathNotAccessibleException) {
      e.printStackTrace()
      promise.reject(INVALID_PATH, e)
    }
  }

  fun readJson(filepath: String, promise: Promise) {
    try {
      val bytes =
        fileBackend.read(ensureWhiteListedPath(filepath))
      val typeRef: TypeReference<MutableMap<String, Any?>?> =
        object : TypeReference<MutableMap<String, Any?>?>() {
        }
      promise.resolve(
        Arguments.makeNativeMap(
          ObjectMapper().readValue<MutableMap<String, Any?>?>(
            bytes,
            typeRef
          )
        )
      )
    } catch (e: FileNotFoundException) {
      e.printStackTrace()
      promise.resolve(null)
    } catch (e: JsonParseException) {
      e.printStackTrace()
      promise.reject(ERROR_SERIALIZATION_FAILED, "Failed to deserialize JSON", e)
    } catch (e: JsonMappingException) {
      e.printStackTrace()
      promise.reject(ERROR_SERIALIZATION_FAILED, "Failed to deserialize JSON", e)
    } catch (e: IOException) {
      e.printStackTrace()
      promise.reject(ERROR_READ_FAILED, "Failed reading file from disk")
    } catch (e: PathNotAccessibleException) {
      e.printStackTrace()
      promise.reject(INVALID_PATH, e)
    }
  }

  fun getFileSize(filePath: String, promise: Promise) {
    try {
      val size = fileBackend.getFileSize(ensureWhiteListedPath(filePath))
      promise.resolve(size.toDouble())
    } catch (_: FileNotFoundException) {
      promise.reject(ERROR_READ_FAILED, "File does not exist")
    } catch (e: IOException) {
      e.printStackTrace()
      promise.reject(ERROR_READ_FAILED, "Failed to get file size")
    } catch (e: PathNotAccessibleException) {
      e.printStackTrace()
      promise.reject(INVALID_PATH, e)
    }
  }

  fun writeChunk(blob: ReadableMap, filePath: String, offset: Double, promise: Promise) {
    val byteOffset = toByteCount(offset) ?: run {
      promise.reject(ERROR_INVALID_ARGUMENT, "Invalid offset")
      return
    }

    val bytes = resolveBlobBytes(blob) ?: run {
      promise.reject(ERROR_INVALID_BLOB, "The specified blob is invalid")
      return
    }

    // The blob is deliberately not released: Blob.slice() shares the parent's blobId, so releasing
    // after the first chunk would invalidate every later slice. The JS owner closes it (as on iOS).
    writeChunkBytes(bytes, filePath, byteOffset, promise)
  }

  fun saveBase64(base64: String, filePath: String, promise: Promise) {
    val bytes = decodeBase64Strict(base64) ?: run {
      promise.reject(ERROR_INVALID_BLOB, "Invalid base64 string")
      return
    }

    if (saveBytes(bytes, filePath, promise)) {
      promise.resolve(null)
    }
  }

  fun writeChunkBase64(base64: String, filePath: String, offset: Double, promise: Promise) {
    val byteOffset = toByteCount(offset) ?: run {
      promise.reject(ERROR_INVALID_ARGUMENT, "Invalid offset")
      return
    }

    val bytes = decodeBase64Strict(base64) ?: run {
      promise.reject(ERROR_INVALID_BLOB, "Invalid base64 string")
      return
    }

    writeChunkBytes(bytes, filePath, byteOffset, promise)
  }

  /** Returns the bytes a JS blob ref points at, or null when the ref is malformed or no longer resolvable. */
  private fun resolveBlobBytes(blob: ReadableMap): ByteArray? {
    return try {
      val blobId = blob.getString("blobId") ?: return null
      val blobModule = reactContext.nativeModule<BlobModule>(BlobModule.NAME) ?: return null
      blobModule.resolve(blobId, blob.getInt("offset"), blob.getInt("size"))
    } catch (e: Exception) {
      // Missing or mistyped offset/size keys throw from ReadableMap.getInt.
      e.printStackTrace()
      null
    }
  }

  /**
   * Strict RFC 4648 decoding, matching iOS `Data(base64Encoded:)`: rejects whitespace/line breaks,
   * non-alphabet characters and missing padding instead of silently skipping them like
   * android.util.Base64.DEFAULT does. Returns null for invalid input.
   */
  private fun decodeBase64Strict(base64: String): ByteArray? {
    if (base64.length % 4 != 0) return null
    return try {
      java.util.Base64.getDecoder().decode(base64)
    } catch (_: IllegalArgumentException) {
      null
    }
  }

  /** Saves [bytes] to [filePath]; on failure rejects [promise] and returns false. Does not resolve. */
  private fun saveBytes(bytes: ByteArray, filePath: String, promise: Promise): Boolean {
    try {
      fileBackend.save(bytes, ensureWhiteListedPath(filePath))
      return true
    } catch (e: PathNotAccessibleException) {
      e.printStackTrace()
      promise.reject(INVALID_PATH, e)
    } catch (e: IOException) {
      e.printStackTrace()
      promise.reject(ERROR_CACHE_FAILED, "Failed writing file to disk")
    } catch (e: Exception) {
      // GeneralSecurityException and keystore runtime errors from EncryptedFile must still settle the promise.
      e.printStackTrace()
      promise.reject(ERROR_CACHE_FAILED, "Failed writing file to disk")
    }
    return false
  }

  private fun writeChunkBytes(bytes: ByteArray, filePath: String, offset: Long, promise: Promise) {
    try {
      fileBackend.writeChunk(bytes, ensureWhiteListedPath(filePath), offset)
      promise.resolve(null)
    } catch (e: ChunkOffsetOutOfRangeException) {
      promise.reject(ERROR_INVALID_ARGUMENT, e.message ?: "Offset is beyond the end of the file")
    } catch (e: PathNotAccessibleException) {
      e.printStackTrace()
      promise.reject(INVALID_PATH, e)
    } catch (e: IOException) {
      e.printStackTrace()
      promise.reject(ERROR_CACHE_FAILED, "Failed writing chunk to disk")
    } catch (e: Exception) {
      e.printStackTrace()
      promise.reject(ERROR_CACHE_FAILED, "Failed writing chunk to disk")
    }
  }

  /**
   * Completes a chunked download: truncates [filePath] to [length], encrypts it when encryption is
   * enabled and moves it to [destinationPath]. Only for files written via writeChunk/writeChunkBase64.
   */
  fun finalizeChunkedFile(filePath: String, length: Double, destinationPath: String, promise: Promise) {
    val sourcePath: String
    val targetPath: String
    try {
      sourcePath = ensureWhiteListedPath(filePath)
      targetPath = ensureWhiteListedPath(destinationPath)
    } catch (e: PathNotAccessibleException) {
      e.printStackTrace()
      promise.reject(INVALID_PATH, e)
      return
    }

    val expectedLength = toByteCount(length) ?: run {
      promise.reject(ERROR_INVALID_ARGUMENT, "Invalid length")
      return
    }

    val samePath = try {
      File(sourcePath).canonicalPath == File(targetPath).canonicalPath
    } catch (e: IOException) {
      false
    }
    if (samePath) {
      promise.reject(ERROR_INVALID_ARGUMENT, "Source and destination must differ")
      return
    }

    val size = try {
      fileBackend.getFileSize(sourcePath)
    } catch (_: FileNotFoundException) {
      promise.reject(ERROR_READ_FAILED, "File does not exist")
      return
    } catch (e: IOException) {
      e.printStackTrace()
      promise.reject(ERROR_READ_FAILED, "Path is not a file")
      return
    }

    if (size < expectedLength) {
      promise.reject(ERROR_READ_FAILED, "File is shorter than the requested length")
      return
    }

    if (fileBackend.isDirectory(targetPath)) {
      promise.reject(ERROR_MOVE_FAILED, "Destination is a directory")
      return
    }

    try {
      fileBackend.truncateChunkedFile(sourcePath, expectedLength)
    } catch (e: IOException) {
      e.printStackTrace()
      promise.reject(ERROR_CACHE_FAILED, "Failed to finalize chunked file")
      return
    }

    try {
      fileBackend.commitChunkedFile(sourcePath, targetPath)
    } catch (e: IOException) {
      e.printStackTrace()
      promise.reject(ERROR_MOVE_FAILED, "Failed to move file")
      return
    } catch (e: GeneralSecurityException) {
      e.printStackTrace()
      promise.reject(ERROR_MOVE_FAILED, "Failed to move file")
      return
    } catch (e: Exception) {
      // Anything unexpected must still settle the promise (e.g. runtime errors from the keystore).
      e.printStackTrace()
      promise.reject(ERROR_MOVE_FAILED, "Failed to move file")
      return
    }

    promise.resolve(null)
  }

  /** Returns [value] as a byte count/offset, or null unless it is a finite, non-negative integer within JS safe-integer range. */
  private fun toByteCount(value: Double): Long? {
    if (!value.isFinite() || value < 0 || value != Math.floor(value) || value > MAX_SAFE_INTEGER) {
      return null
    }
    return value.toLong()
  }

  fun getConstants(): Map<String, Any> {
    return mapOf(
      "DocumentDirectoryPath" to filesDir,
      "SUPPORTS_DIRECTORY_MOVE" to true, // Client uses this const to identify if functionality is supported
      "SUPPORTS_ENCRYPTION" to true
    )
  }

  @Throws(IOException::class)
  private fun read(filePath: String): ReadableMap {
    val data = fileBackend.read(filePath)

    val blobModule = reactContext.nativeModule<BlobModule>(BlobModule.NAME)
    val blob: WritableMap = WritableNativeMap()
    blob.putString("blobId", blobModule!!.store(data))
    blob.putInt("offset", 0)
    blob.putInt("size", data.size)
    return blob
  }

  @Throws(PathNotAccessibleException::class)
  private fun ensureWhiteListedPath(path: String): String {
    // Canonicalize first so "../" can't escape a root, and require a "/" boundary so a
    // sibling like "<filesDir>Evil" doesn't match "<filesDir>".
    val canonical = try {
      File(path).canonicalPath
    } catch (e: IOException) {
      throw PathNotAccessibleException(path)
    }
    val isAllowed = path.startsWith("/") && allowedRoots.any { root ->
      canonical == root || canonical.startsWith("$root/")
    }
    if (!isAllowed) {
      throw PathNotAccessibleException(path)
    }
    return path
  }

  companion object {
    const val NAME: String = "NativeFsModule"

    private const val MAX_SAFE_INTEGER = 9007199254740991.0

    private const val ERROR_INVALID_BLOB = "ERROR_INVALID_BLOB"
    private const val ERROR_READ_FAILED = "ERROR_READ_FAILED"
    private const val ERROR_CACHE_FAILED = "ERROR_CACHE_FAILED"
    private const val ERROR_MOVE_FAILED = "ERROR_MOVE_FAILED"
    private const val ERROR_INVALID_ARGUMENT = "ERROR_INVALID_ARGUMENT"
    private const val ERROR_SERIALIZATION_FAILED = "ERROR_SERIALIZATION_FAILED"
    private const val INVALID_PATH = "INVALID_PATH"
  }
}
