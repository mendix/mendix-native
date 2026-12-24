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
import java.io.IOException
import java.io.OutputStream

// Encryption stays off: the JVM test environment has no AndroidKeyStore.
@RunWith(RobolectricTestRunner::class)
class FileBackendChunkedFileTest {
  private lateinit var backend: FileBackend
  private lateinit var dir: File

  @Before
  fun setUp() {
    val context = RuntimeEnvironment.getApplication()
    backend = FileBackend(context).apply { setEncryptionEnabled(false) }
    dir = File(context.cacheDir, "chunked-file-test").apply {
      deleteRecursively()
      mkdirs()
    }
  }

  @After
  fun tearDown() {
    dir.deleteRecursively()
  }

  @Test
  fun truncateChunkedFileShortensFile() {
    val file = File(dir, "a.part").apply { writeBytes(byteArrayOf(1, 2, 3, 4, 5, 6, 7, 8, 9, 10)) }

    backend.truncateChunkedFile(file.absolutePath, 6)

    assertArrayEquals(byteArrayOf(1, 2, 3, 4, 5, 6), file.readBytes())
  }

  @Test
  fun truncateChunkedFileToExactLengthKeepsContent() {
    val file = File(dir, "a.part").apply { writeBytes(byteArrayOf(1, 2, 3)) }

    backend.truncateChunkedFile(file.absolutePath, 3)

    assertArrayEquals(byteArrayOf(1, 2, 3), file.readBytes())
  }

  @Test
  fun truncateChunkedFileToZeroEmptiesFile() {
    val file = File(dir, "a.part").apply { writeBytes(byteArrayOf(1, 2, 3)) }

    backend.truncateChunkedFile(file.absolutePath, 0)

    assertEquals(0L, file.length())
  }

  @Test
  fun commitChunkedFileMovesFileAndRemovesSource() {
    val src = File(dir, "a.part").apply { writeBytes(byteArrayOf(1, 2, 3)) }
    val dest = File(dir, "nested/final.bin")

    backend.commitChunkedFile(src.absolutePath, dest.absolutePath)

    assertFalse(src.exists())
    assertArrayEquals(byteArrayOf(1, 2, 3), dest.readBytes())
  }

  @Test
  fun commitChunkedFileReplacesExistingDestination() {
    val src = File(dir, "a.part").apply { writeBytes(byteArrayOf(1, 2, 3)) }
    val dest = File(dir, "final.bin").apply { writeBytes(byteArrayOf(9, 9, 9, 9, 9)) }

    backend.commitChunkedFile(src.absolutePath, dest.absolutePath)

    assertFalse(src.exists())
    assertArrayEquals(byteArrayOf(1, 2, 3), dest.readBytes())
  }

  // Stand-in for the EncryptedFile stream: same contract (replaces a stale file), plain bytes.
  private fun fakeOpenOutput(path: String): OutputStream {
    val file = File(path)
    file.delete()
    file.parentFile?.mkdirs()
    return object : OutputStream() {
      private val out = FileOutputStream(file)
      override fun write(b: Int) = out.write(b)
      override fun close() = out.close()
    }
  }

  @Test
  fun commitEncryptedWritesDestinationRemovesSourceAndTempDir() {
    val src = File(dir, "a.part").apply { writeBytes(byteArrayOf(1, 2, 3)) }
    val dest = File(dir, "final.bin")

    backend.commitEncrypted(src, dest, ::fakeOpenOutput)

    assertFalse(src.exists())
    assertArrayEquals(byteArrayOf(1, 2, 3), dest.readBytes())
    assertFalse(File(dir, ".finalize-tmp").exists())
  }

  @Test
  fun commitEncryptedReplacesExistingDestination() {
    val src = File(dir, "a.part").apply { writeBytes(byteArrayOf(1, 2, 3)) }
    val dest = File(dir, "final.bin").apply { writeBytes(byteArrayOf(9, 9, 9, 9, 9)) }

    backend.commitEncrypted(src, dest, ::fakeOpenOutput)

    assertArrayEquals(byteArrayOf(1, 2, 3), dest.readBytes())
  }

  @Test
  fun commitEncryptedIgnoresStaleTempFile() {
    val src = File(dir, "a.part").apply { writeBytes(byteArrayOf(1, 2, 3)) }
    val dest = File(dir, "final.bin")
    File(dir, ".finalize-tmp").mkdirs()
    File(dir, ".finalize-tmp/final.bin").writeBytes(byteArrayOf(7, 7, 7, 7))

    // A stream that, like EncryptedFile, refuses to open an existing file.
    backend.commitEncrypted(src, dest) { path ->
      if (File(path).exists()) throw IOException("File already exists")
      fakeOpenOutput(path)
    }

    assertArrayEquals(byteArrayOf(1, 2, 3), dest.readBytes())
    assertFalse(File(dir, ".finalize-tmp").exists())
  }

  @Test
  fun commitEncryptedFailureKeepsSourceAndExistingDestination() {
    val src = File(dir, "a.part").apply { writeBytes(byteArrayOf(1, 2, 3)) }
    val dest = File(dir, "final.bin").apply { writeBytes(byteArrayOf(9, 9, 9)) }

    try {
      backend.commitEncrypted(src, dest) { path ->
        val real = fakeOpenOutput(path)
        object : OutputStream() {
          override fun write(b: Int) {
            real.write(b)
            throw IOException("disk full")
          }
          override fun close() = real.close()
        }
      }
      fail("expected IOException")
    } catch (_: IOException) {
    }

    assertArrayEquals(byteArrayOf(1, 2, 3), src.readBytes())
    assertArrayEquals(byteArrayOf(9, 9, 9), dest.readBytes())
    assertFalse(File(dir, ".finalize-tmp").exists())
  }

  @Test
  fun removeConsumedSourceDeletesFile() {
    val src = File(dir, "a.part").apply { writeBytes(byteArrayOf(1, 2, 3)) }

    backend.removeConsumedSource(src)

    assertFalse(src.exists())
  }

  @Test
  fun removeConsumedSourceEmptiesFileWhenDeleteFails() {
    val locked = File(dir, "locked").apply { mkdirs() }
    val src = File(locked, "a.part").apply { writeBytes(byteArrayOf(1, 2, 3)) }
    // A read-only parent directory makes delete() fail while the file itself stays writable.
    assertTrue(locked.setWritable(false))
    try {
      if (!locked.canWrite()) {
        backend.removeConsumedSource(src)

        assertTrue(src.exists())
        assertEquals(0L, src.length())
      }
    } finally {
      locked.setWritable(true)
    }
  }

  @Test
  fun writeChunkCreatesFileAtOffsetZero() {
    val file = File(dir, "new.part")

    backend.writeChunk(byteArrayOf(1, 2, 3), file.absolutePath, 0)

    assertArrayEquals(byteArrayOf(1, 2, 3), file.readBytes())
  }

  @Test
  fun writeChunkAppendsAtEndAndOverwritesInside() {
    val file = File(dir, "a.part").apply { writeBytes(byteArrayOf(1, 2, 3)) }

    backend.writeChunk(byteArrayOf(4, 5), file.absolutePath, 3)
    backend.writeChunk(byteArrayOf(9), file.absolutePath, 1)

    assertArrayEquals(byteArrayOf(1, 9, 3, 4, 5), file.readBytes())
  }

  @Test
  fun writeChunkRejectsOffsetPastEndOfFile() {
    val file = File(dir, "a.part").apply { writeBytes(byteArrayOf(1, 2, 3)) }

    try {
      backend.writeChunk(byteArrayOf(4), file.absolutePath, 4)
      fail("Expected ChunkOffsetOutOfRangeException")
    } catch (_: ChunkOffsetOutOfRangeException) {
    }

    assertArrayEquals(byteArrayOf(1, 2, 3), file.readBytes())
  }

  @Test
  fun writeChunkRejectsNonZeroOffsetForMissingFile() {
    val file = File(dir, "missing.part")

    try {
      backend.writeChunk(byteArrayOf(1), file.absolutePath, 1)
      fail("Expected ChunkOffsetOutOfRangeException")
    } catch (_: ChunkOffsetOutOfRangeException) {
    }

    assertFalse(file.exists())
  }
}
