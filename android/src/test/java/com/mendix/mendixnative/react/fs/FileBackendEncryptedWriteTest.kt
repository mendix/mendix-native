package com.mendix.mendixnative.react.fs

import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import java.io.File
import java.io.FileOutputStream
import java.io.FilterOutputStream
import java.io.IOException
import java.io.OutputStream

// The JVM test environment has no AndroidKeyStore, so a stand-in "encrypting" stream is injected.
@RunWith(RobolectricTestRunner::class)
class FileBackendEncryptedWriteTest {
  private lateinit var backend: FileBackend
  private lateinit var dir: File
  private val openedPaths = mutableListOf<String>()

  private val plain = "secret content".toByteArray()

  private fun scramble(bytes: ByteArray) = ByteArray(bytes.size) { (bytes[it].toInt() xor 0x5A).toByte() }

  /** Mimics getEncryptedFileOutputStream: creates the parent directory and scrambles what is written. */
  private val openScrambled: (String) -> OutputStream = { path ->
    openedPaths.add(path)
    File(path).parentFile?.mkdirs()
    object : FilterOutputStream(FileOutputStream(path)) {
      override fun write(b: Int) {
        out.write(b xor 0x5A)
      }
    }
  }

  @Before
  fun setUp() {
    val context = RuntimeEnvironment.getApplication()
    backend = FileBackend(context)
    dir = File(context.cacheDir, "encrypted-write-test").apply {
      deleteRecursively()
      mkdirs()
    }
  }

  @After
  fun tearDown() {
    dir.deleteRecursively()
  }

  @Test
  fun writesNewFileThroughTheEncryptingStream() {
    val dest = File(dir, "a.bin")

    backend.writeEncryptedAtomically(plain, dest, openScrambled)

    assertArrayEquals(scramble(plain), dest.readBytes())
  }

  @Test
  fun overwritingAnExistingFileNeverStoresPlaintext() {
    val dest = File(dir, "a.bin")
    backend.writeEncryptedAtomically("old content".toByteArray(), dest, openScrambled)

    backend.writeEncryptedAtomically(plain, dest, openScrambled)

    assertArrayEquals(scramble(plain), dest.readBytes())
  }

  @Test
  fun encryptsUnderTheDestinationFileName() {
    // EncryptedFile binds the file name, so the temp file must carry the destination's name.
    val dest = File(dir, "a.bin")

    backend.writeEncryptedAtomically(plain, dest, openScrambled)

    assertEquals(1, openedPaths.size)
    assertEquals(dest.name, File(openedPaths[0]).name)
    assertFalse(File(openedPaths[0]).absolutePath == dest.absolutePath)
  }

  @Test
  fun createsMissingParentDirectories() {
    val dest = File(dir, "nested/deeper/a.bin")

    backend.writeEncryptedAtomically(plain, dest, openScrambled)

    assertArrayEquals(scramble(plain), dest.readBytes())
  }

  @Test
  fun leavesNoTempFilesBehind() {
    val dest = File(dir, "a.bin")

    backend.writeEncryptedAtomically(plain, dest, openScrambled)

    assertArrayEquals(arrayOf("a.bin"), dir.list())
  }

  @Test
  fun failedWriteKeepsTheExistingFileAndCleansUp() {
    val dest = File(dir, "a.bin")
    backend.writeEncryptedAtomically("old content".toByteArray(), dest, openScrambled)
    val failing: (String) -> OutputStream = { path ->
      File(path).parentFile?.mkdirs()
      object : FilterOutputStream(FileOutputStream(path)) {
        override fun write(b: Int) {
          throw IOException("disk full")
        }
      }
    }

    try {
      backend.writeEncryptedAtomically(plain, dest, failing)
      fail("Expected IOException")
    } catch (_: IOException) {
    }

    assertArrayEquals(scramble("old content".toByteArray()), dest.readBytes())
    assertArrayEquals(arrayOf("a.bin"), dir.list())
  }

  @Test
  fun rejectsADirectoryDestination() {
    val dest = File(dir, "folder").apply { mkdirs() }

    try {
      backend.writeEncryptedAtomically(plain, dest, openScrambled)
      fail("Expected IOException")
    } catch (_: IOException) {
    }

    assertTrue(dest.isDirectory)
    assertTrue(openedPaths.isEmpty())
  }

  @Test
  fun saveWithEncryptionDisabledWritesPlainBytes() {
    val dest = File(dir, "a.bin")
    backend.setEncryptionEnabled(false)

    backend.save(plain, dest.absolutePath)
    backend.save("newer".toByteArray(), dest.absolutePath)

    assertArrayEquals("newer".toByteArray(), dest.readBytes())
  }

  @Test
  fun moveFileWithEncryptionDisabledRenames() {
    val src = File(dir, "a.bin").apply { writeBytes(plain) }
    val dest = File(dir, "moved/b.bin")
    backend.setEncryptionEnabled(false)

    backend.moveFile(src.absolutePath, dest.absolutePath)

    assertFalse(src.exists())
    assertArrayEquals(plain, dest.readBytes())
  }
}
