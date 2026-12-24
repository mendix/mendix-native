package com.mendix.mendixnative.react.fs

internal class ChunkOffsetOutOfRangeException(offset: Long, fileSize: Long) : Exception(
  "Offset $offset is beyond the end of the file ($fileSize bytes)"
)
