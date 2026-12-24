import { Platform } from 'react-native';
import { describe, test, expect } from 'react-native-harness';
import { NativeFileSystem } from 'mendix-native';

// React Native's Blob exposes its native reference, which the DOM Blob type lacks.
type RNBlob = {
  data: Parameters<typeof NativeFileSystem.save>[0];
  close(): void;
};

describe('NativeFileSystem', () => {
  const testFile = 'test-file.txt';
  const notWhiteListedMessage =
    'Path needs to be an absolute path to the apps accessible space.';

  describe('Constants', () => {
    test('should have constants defined', () => {
      const documentDirectory = NativeFileSystem.DocumentDirectoryPath;
      const relativePath =
        NativeFileSystem.relativeToDocumentsAbsolutePath(testFile);
      expect(typeof documentDirectory).toBe('string');
      expect(documentDirectory.length).toBeGreaterThan(0);
      expect(relativePath).toBe(`${documentDirectory}/${testFile}`);
      expect(NativeFileSystem.SUPPORTS_DIRECTORY_MOVE).toBe(true);
      expect(NativeFileSystem.SUPPORTS_ENCRYPTION).toBe(true);
    });
  });

  describe('fileExists', () => {
    test('should return false for non-existent file', async () => {
      const exists = await NativeFileSystem.fileExists(
        NativeFileSystem.relativeToDocumentsAbsolutePath(
          'non-existent-file.txt'
        )
      );
      expect(exists).toBe(false);
    });

    test('should throw for non white listed path', async () => {
      try {
        await NativeFileSystem.fileExists(testFile);
        expect(true).toBe(false); // This should not be reached
      } catch (error: any) {
        const errorMessage =
          'Path needs to be an absolute path to the apps accessible space.';
        expect(error.message).contains(errorMessage);
      }
    });

    test('should throw for paths escaping the documents directory', async () => {
      const documentDirectory = NativeFileSystem.DocumentDirectoryPath;
      const escapingPaths = [
        `${documentDirectory}/../escape.txt`,
        `${documentDirectory}Evil/escape.txt`,
      ];
      for (const path of escapingPaths) {
        await expect(NativeFileSystem.fileExists(path)).rejects.toThrow(
          notWhiteListedMessage
        );
      }
    });

    test('should allow normalized paths inside the documents directory', async () => {
      const exists = await NativeFileSystem.fileExists(
        `${NativeFileSystem.DocumentDirectoryPath}/sub/../non-existent-file.txt`
      );
      expect(exists).toBe(false);
    });

    test('should return true for created file', async () => {
      // Create a test file first using writeJson
      const testPath =
        NativeFileSystem.relativeToDocumentsAbsolutePath('exists-test.json');
      await NativeFileSystem.writeJson({ test: 'data' }, testPath);

      const exists = await NativeFileSystem.fileExists(testPath);
      expect(exists).toBe(true);

      // Cleanup
      await NativeFileSystem.remove(testPath);
    });
  });

  describe('writeJson and readJson', () => {
    test('should write and read JSON object', async () => {
      const testData = { name: 'John', age: 30, active: true };
      const filePath =
        NativeFileSystem.relativeToDocumentsAbsolutePath('test-object.json');

      await NativeFileSystem.writeJson(testData, filePath);
      const readData =
        await NativeFileSystem.readJson<typeof testData>(filePath);

      expect(readData).toEqual(testData);

      // Cleanup
      await NativeFileSystem.remove(filePath);
    });

    test('should handle nested JSON structures', async () => {
      const testData = {
        user: {
          name: 'Alice',
          address: {
            street: '123 Main St',
            city: 'Springfield',
          },
        },
        items: [1, 2, 3],
      };
      const filePath =
        NativeFileSystem.relativeToDocumentsAbsolutePath('test-nested.json');

      await NativeFileSystem.writeJson(testData, filePath);
      const readData =
        await NativeFileSystem.readJson<typeof testData>(filePath);

      expect(readData).toEqual(testData);

      // Cleanup
      await NativeFileSystem.remove(filePath);
    });

    test('should handle empty object', async () => {
      const testData = {};
      const filePath =
        NativeFileSystem.relativeToDocumentsAbsolutePath('test-empty.json');

      await NativeFileSystem.writeJson(testData, filePath);
      const readData = await NativeFileSystem.readJson(filePath);

      expect(readData).toEqual(testData);

      // Cleanup
      await NativeFileSystem.remove(filePath);
    });

    test('should overwrite existing file', async () => {
      const filePath = NativeFileSystem.relativeToDocumentsAbsolutePath(
        'test-overwrite.json'
      );

      await NativeFileSystem.writeJson({ version: 1 }, filePath);
      await NativeFileSystem.writeJson({ version: 2 }, filePath);

      const readData = await NativeFileSystem.readJson<{ version: number }>(
        filePath
      );
      expect(readData).toEqual({ version: 2 });

      // Cleanup
      await NativeFileSystem.remove(filePath);
    });

    test('should resolve null for non-existent file', async () => {
      const readData = await NativeFileSystem.readJson(
        NativeFileSystem.relativeToDocumentsAbsolutePath('non-existent.json')
      );
      // iOS resolves undefined, Android resolves null.
      expect(readData == null).toBe(true);
    });
  });

  describe('remove', () => {
    test('should remove existing file', async () => {
      const filePath =
        NativeFileSystem.relativeToDocumentsAbsolutePath('test-remove.json');

      await NativeFileSystem.writeJson({ test: 'data' }, filePath);
      await NativeFileSystem.remove(filePath);

      const exists = await NativeFileSystem.fileExists(filePath);
      expect(exists).toBe(false);
    });

    test('should handle removing non-existent file', async () => {
      const filePath =
        NativeFileSystem.relativeToDocumentsAbsolutePath('non-existent.json');

      // Should not throw error
      await expect(NativeFileSystem.remove(filePath)).resolves.not.toThrow();
    });

    test('should throw for non white listed path', async () => {
      try {
        await NativeFileSystem.remove(testFile);
        expect(true).toBe(false); // This should not be reached
      } catch (error: any) {
        expect(error.message).contains(notWhiteListedMessage);
      }
    });
  });

  describe('move', () => {
    test('should move file to new location', async () => {
      const sourcePath =
        NativeFileSystem.relativeToDocumentsAbsolutePath('source-file.json');
      const destPath =
        NativeFileSystem.relativeToDocumentsAbsolutePath('dest-file.json');

      const testData = { moved: true };
      await NativeFileSystem.writeJson(testData, sourcePath);
      await NativeFileSystem.move(sourcePath, destPath);

      const sourceExists = await NativeFileSystem.fileExists(sourcePath);
      const destExists = await NativeFileSystem.fileExists(destPath);

      expect(sourceExists).toBe(false);
      expect(destExists).toBe(true);

      const readData =
        await NativeFileSystem.readJson<typeof testData>(destPath);
      expect(readData).toEqual(testData);

      // Cleanup
      await NativeFileSystem.remove(destPath);
    });

    test('should preserve file content after move', async () => {
      const sourcePath =
        NativeFileSystem.relativeToDocumentsAbsolutePath('original.json');
      const destPath =
        NativeFileSystem.relativeToDocumentsAbsolutePath('moved.json');

      const testData = { name: 'Test', values: [1, 2, 3] };
      await NativeFileSystem.writeJson(testData, sourcePath);
      await NativeFileSystem.move(sourcePath, destPath);

      const readData =
        await NativeFileSystem.readJson<typeof testData>(destPath);
      expect(readData).toEqual(testData);

      // Cleanup
      await NativeFileSystem.remove(destPath);
    });

    test('should reject and not create destination for non-existent source', async () => {
      const sourcePath = NativeFileSystem.relativeToDocumentsAbsolutePath(
        'missing-source.json'
      );
      const destPath =
        NativeFileSystem.relativeToDocumentsAbsolutePath('missing-dest.json');

      await expect(
        NativeFileSystem.move(sourcePath, destPath)
      ).rejects.toBeDefined();
      expect(await NativeFileSystem.fileExists(destPath)).toBe(false);
    });
  });

  describe('save and read', () => {
    test('should round-trip blob content through the blob manager', async () => {
      const filePath =
        NativeFileSystem.relativeToDocumentsAbsolutePath('test-blob.txt');
      // Keep a reference so the blob isn't released before save resolves.
      const blob = new Blob(['hello mendix']) as unknown as RNBlob;

      await NativeFileSystem.save(blob.data, filePath);
      const readBlob = await NativeFileSystem.read(filePath);
      const dataUrl = await NativeFileSystem.readAsDataURL(filePath);

      expect(typeof readBlob.blobId).toBe('string');
      expect(dataUrl).toContain(btoa('hello mendix'));

      // Cleanup
      blob.close();
      await NativeFileSystem.remove(filePath);
    });
  });

  describe('readAsText', () => {
    test('should throw for non white listed path', async () => {
      try {
        await NativeFileSystem.readAsText(testFile);
        expect(true).toBe(false); // This should not be reached
      } catch (error: any) {
        expect(error.message).contains(notWhiteListedMessage);
      }
    });

    test('should read file content as UTF-8 text', async () => {
      const filePath =
        NativeFileSystem.relativeToDocumentsAbsolutePath('test-text.json');
      const testData = { greeting: 'héllo' };

      await NativeFileSystem.writeJson(testData, filePath);
      const text = await NativeFileSystem.readAsText(filePath);

      expect(JSON.parse(text)).toEqual(testData);

      // Cleanup
      await NativeFileSystem.remove(filePath);
    });
  });

  describe('list', () => {
    test('should list files in directory', async () => {
      const dirPath = NativeFileSystem.DocumentDirectoryPath;
      const files = await NativeFileSystem.list(dirPath);

      expect(Array.isArray(files)).toBe(true);
    });

    test('should return array of strings', async () => {
      const dirPath = NativeFileSystem.DocumentDirectoryPath;
      const files = await NativeFileSystem.list(dirPath);

      files.forEach((file) => {
        expect(typeof file).toBe('string');
      });
    });
  });

  describe('relativeToDocumentsAbsolutePath', () => {
    test('should convert relative path to absolute', () => {
      const relativePath = 'test-file.txt';
      const absolutePath =
        NativeFileSystem.relativeToDocumentsAbsolutePath(relativePath);

      expect(absolutePath).toContain(NativeFileSystem.DocumentDirectoryPath);
      expect(absolutePath).toContain(relativePath);
    });

    test('should return same path if already absolute', () => {
      const absolutePath = `${NativeFileSystem.DocumentDirectoryPath}/test.txt`;
      const result =
        NativeFileSystem.relativeToDocumentsAbsolutePath(absolutePath);

      expect(result).toBe(absolutePath);
    });

    test('should handle nested paths', () => {
      const relativePath = 'folder/subfolder/file.txt';
      const absolutePath =
        NativeFileSystem.relativeToDocumentsAbsolutePath(relativePath);

      expect(absolutePath).toContain(NativeFileSystem.DocumentDirectoryPath);
      expect(absolutePath).toContain('folder/subfolder/file.txt');
    });
  });

  describe('setEncryptionEnabled', () => {
    test('should call setEncryptionEnabled with true', () => {
      expect(() => {
        NativeFileSystem.setEncryptionEnabled(true);
      }).not.toThrow();
    });

    test('should call setEncryptionEnabled with false', () => {
      expect(() => {
        NativeFileSystem.setEncryptionEnabled(false);
      }).not.toThrow();
    });

    test('should be callable multiple times', () => {
      expect(() => {
        NativeFileSystem.setEncryptionEnabled(true);
        NativeFileSystem.setEncryptionEnabled(false);
        NativeFileSystem.setEncryptionEnabled(true);
      }).not.toThrow();
    });
  });

  describe('getFileSize', () => {
    test('should throw for non-existent file', async () => {
      const filePath = NativeFileSystem.relativeToDocumentsAbsolutePath(
        'non-existent-size.bin'
      );
      try {
        await NativeFileSystem.getFileSize(filePath);
        expect(true).toBe(false);
      } catch (error: any) {
        expect(error.message).contains('File does not exist');
      }
    });

    test('should return 0 for existing empty file', async () => {
      const filePath =
        NativeFileSystem.relativeToDocumentsAbsolutePath('empty-size.bin');
      await NativeFileSystem.writeChunkBase64('', filePath, 0);

      const size = await NativeFileSystem.getFileSize(filePath);
      expect(size).toBe(0);

      await NativeFileSystem.remove(filePath);
    });

    test('should return correct size for existing file', async () => {
      const filePath =
        NativeFileSystem.relativeToDocumentsAbsolutePath('size-test.json');
      const testData = { hello: 'world' };
      await NativeFileSystem.writeJson(testData, filePath);

      const size = await NativeFileSystem.getFileSize(filePath);
      expect(size).toBeGreaterThan(0);

      await NativeFileSystem.remove(filePath);
    });

    test('should throw for non white listed path', async () => {
      try {
        await NativeFileSystem.getFileSize('invalid-path.bin');
        expect(true).toBe(false);
      } catch (error: any) {
        const errorMessage =
          'Path needs to be an absolute path to the apps accessible space.';
        expect(error.message).contains(errorMessage);
      }
    });
  });

  describe('saveBase64', () => {
    test('should save decoded base64 data to file', async () => {
      const filePath =
        NativeFileSystem.relativeToDocumentsAbsolutePath('save-base64.bin');

      const base64 = btoa(String.fromCharCode(1, 2, 3, 4));
      await NativeFileSystem.saveBase64(base64, filePath);

      // Not asserting on getFileSize: saveBase64 goes through the regular save
      // path, so with encryption enabled the on-disk size includes overhead.
      // readAsDataURL decrypts, so it verifies the stored content.
      const dataUrl = await NativeFileSystem.readAsDataURL(filePath);
      expect(dataUrl).contains(base64);

      await NativeFileSystem.remove(filePath);
    });

    test('should throw for non white listed path', async () => {
      const base64 = btoa(String.fromCharCode(1, 2, 3));
      try {
        await NativeFileSystem.saveBase64(base64, 'invalid-path.bin');
        expect(true).toBe(false);
      } catch (error: any) {
        const errorMessage =
          'Path needs to be an absolute path to the apps accessible space.';
        expect(error.message).contains(errorMessage);
      }
    });
  });

  describe('writeChunkBase64', () => {
    test('should create file and write first chunk', async () => {
      const filePath =
        NativeFileSystem.relativeToDocumentsAbsolutePath('chunk-test.bin');

      await NativeFileSystem.remove(filePath);

      const data = new Uint8Array([1, 2, 3, 4, 5]);
      const base64 = btoa(String.fromCharCode(...Array.from(data)));
      await NativeFileSystem.writeChunkBase64(base64, filePath, 0);

      const size = await NativeFileSystem.getFileSize(filePath);
      expect(size).toBe(5);

      await NativeFileSystem.remove(filePath);
    });

    test('should append chunk at offset', async () => {
      const filePath = NativeFileSystem.relativeToDocumentsAbsolutePath(
        'chunk-append-test.bin'
      );

      await NativeFileSystem.remove(filePath);

      const chunk1 = new Uint8Array([1, 2, 3, 4, 5]);
      const chunk2 = new Uint8Array([6, 7, 8, 9, 10]);

      const base64Chunk1 = btoa(String.fromCharCode(...Array.from(chunk1)));
      const base64Chunk2 = btoa(String.fromCharCode(...Array.from(chunk2)));

      await NativeFileSystem.writeChunkBase64(base64Chunk1, filePath, 0);
      await NativeFileSystem.writeChunkBase64(base64Chunk2, filePath, 5);

      const size = await NativeFileSystem.getFileSize(filePath);
      expect(size).toBe(10);

      await NativeFileSystem.remove(filePath);
    });

    test('should throw for non white listed path', async () => {
      const base64 = btoa(String.fromCharCode(1, 2, 3));
      try {
        await NativeFileSystem.writeChunkBase64(base64, 'invalid-path.bin', 0);
        expect(true).toBe(false);
      } catch (error: any) {
        const errorMessage =
          'Path needs to be an absolute path to the apps accessible space.';
        expect(error.message).contains(errorMessage);
      }
    });

    test('should reject a negative offset', async () => {
      const filePath = NativeFileSystem.relativeToDocumentsAbsolutePath(
        'chunk-negative-offset.bin'
      );
      await NativeFileSystem.remove(filePath);

      try {
        await NativeFileSystem.writeChunkBase64(btoa('abc'), filePath, -1);
        expect(true).toBe(false);
      } catch (error: any) {
        expect(error.message).contains('Invalid offset');
      }
      expect(await NativeFileSystem.fileExists(filePath)).toBe(false);
    });

    test('should reject a NaN offset', async () => {
      const filePath = NativeFileSystem.relativeToDocumentsAbsolutePath(
        'chunk-nan-offset.bin'
      );
      await NativeFileSystem.remove(filePath);

      try {
        await NativeFileSystem.writeChunkBase64(btoa('abc'), filePath, NaN);
        expect(true).toBe(false);
      } catch (error: any) {
        expect(error.message).contains('Invalid offset');
      }
      expect(await NativeFileSystem.fileExists(filePath)).toBe(false);
    });

    test('should reject an offset past the end of a missing file', async () => {
      const filePath = NativeFileSystem.relativeToDocumentsAbsolutePath(
        'chunk-gap-missing.bin'
      );
      await NativeFileSystem.remove(filePath);

      try {
        await NativeFileSystem.writeChunkBase64(btoa('abc'), filePath, 1048576);
        expect(true).toBe(false);
      } catch (error: any) {
        expect(error.message).contains('beyond the end of the file');
      }
      expect(await NativeFileSystem.fileExists(filePath)).toBe(false);
    });

    test('should reject an offset past the end of an existing file', async () => {
      const filePath = NativeFileSystem.relativeToDocumentsAbsolutePath(
        'chunk-gap-existing.bin'
      );
      await NativeFileSystem.remove(filePath);
      await NativeFileSystem.writeChunkBase64(btoa('hello'), filePath, 0);

      try {
        await NativeFileSystem.writeChunkBase64(btoa('abc'), filePath, 6);
        expect(true).toBe(false);
      } catch (error: any) {
        expect(error.message).contains('beyond the end of the file');
      }
      expect(await NativeFileSystem.getFileSize(filePath)).toBe(5);

      await NativeFileSystem.remove(filePath);
    });

    test('should allow overwriting at an offset inside the file', async () => {
      const filePath = NativeFileSystem.relativeToDocumentsAbsolutePath(
        'chunk-overwrite.bin'
      );
      await NativeFileSystem.remove(filePath);
      NativeFileSystem.setEncryptionEnabled(false);

      await NativeFileSystem.writeChunkBase64(btoa('hello'), filePath, 0);
      await NativeFileSystem.writeChunkBase64(btoa('LLO!'), filePath, 2);

      expect(await NativeFileSystem.getFileSize(filePath)).toBe(6);
      const dataUrl = await NativeFileSystem.readAsDataURL(filePath);
      expect(dataUrl).toContain(btoa('heLLO!'));

      await NativeFileSystem.remove(filePath);
    });

    // Both platforms decode strictly, so malformed input is rejected instead of written as wrong bytes.
    const malformedBase64: Array<[string, string]> = [
      ['a non-alphabet character', 'AQ!ID'],
      ['line breaks', 'AQID\nBAUG'],
      ['missing padding', 'AQIDBA'],
      // Length is a multiple of 4, so only the alphabet check (not a length check) can reject these.
      ['a non-alphabet character in a correctly sized string', 'AQ!D'],
      ['a line break in a correctly sized string', 'AQID\nBAU='],
    ];
    for (const [label, base64] of malformedBase64) {
      test(`should reject base64 with ${label}`, async () => {
        const filePath = NativeFileSystem.relativeToDocumentsAbsolutePath(
          'chunk-bad-base64.bin'
        );
        await NativeFileSystem.remove(filePath);

        try {
          await NativeFileSystem.writeChunkBase64(base64, filePath, 0);
          expect(true).toBe(false);
        } catch (error: any) {
          expect(error.message).contains('Invalid base64 string');
        }
        expect(await NativeFileSystem.fileExists(filePath)).toBe(false);
      });
    }
  });

  describe('writeChunk', () => {
    test('should write blob chunks at offsets', async () => {
      const filePath = NativeFileSystem.relativeToDocumentsAbsolutePath(
        'chunk-blob-test.bin'
      );
      await NativeFileSystem.remove(filePath);
      NativeFileSystem.setEncryptionEnabled(false);

      // Keep references so the blobs aren't released before writeChunk resolves.
      const blob1 = new Blob(['hello ']) as unknown as RNBlob;
      const blob2 = new Blob(['mendix']) as unknown as RNBlob;

      await NativeFileSystem.writeChunk(blob1.data, filePath, 0);
      await NativeFileSystem.writeChunk(blob2.data, filePath, 6);

      expect(await NativeFileSystem.getFileSize(filePath)).toBe(12);
      const dataUrl = await NativeFileSystem.readAsDataURL(filePath);
      expect(dataUrl).toContain(btoa('hello mendix'));

      blob1.close();
      blob2.close();
      await NativeFileSystem.remove(filePath);
    });

    test('should write consecutive slices of one blob', async () => {
      const filePath = NativeFileSystem.relativeToDocumentsAbsolutePath(
        'chunk-blob-slices.bin'
      );
      await NativeFileSystem.remove(filePath);
      NativeFileSystem.setEncryptionEnabled(false);

      // Slices share the parent's blobId, so writeChunk must not release it after the first chunk.
      const blob = new Blob(['hello mendix']);
      const first = blob.slice(0, 6) as unknown as RNBlob;
      const second = blob.slice(6, 12) as unknown as RNBlob;

      await NativeFileSystem.writeChunk(first.data, filePath, 0);
      await NativeFileSystem.writeChunk(second.data, filePath, 6);

      expect(await NativeFileSystem.getFileSize(filePath)).toBe(12);
      const dataUrl = await NativeFileSystem.readAsDataURL(filePath);
      expect(dataUrl).toContain(btoa('hello mendix'));

      (blob as unknown as RNBlob).close();
      await NativeFileSystem.remove(filePath);
    });
  });

  describe('finalizeChunkedFile', () => {
    const bytes = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10];
    const toBase64 = (values: number[]) => btoa(String.fromCharCode(...values));
    const pathOf = (name: string) =>
      NativeFileSystem.relativeToDocumentsAbsolutePath(name);
    const base64Of = async (filePath: string) => {
      const dataUrl = await NativeFileSystem.readAsDataURL(filePath);
      return dataUrl!.split(',')[1];
    };
    const writePart = async (part: string, values: number[]) => {
      await NativeFileSystem.remove(part);
      await NativeFileSystem.writeChunkBase64(toBase64(values), part, 0);
    };
    const expectRejects = async (
      promise: Promise<unknown>,
      messagePart: string
    ) => {
      try {
        await promise;
        expect(true).toBe(false);
      } catch (error: any) {
        expect(error.message).contains(messagePart);
      }
    };

    test('should truncate the file to length and move it (encryption off)', async () => {
      NativeFileSystem.setEncryptionEnabled(false);
      const part = pathOf('finalize-a.part');
      const dest = pathOf('finalize-a.bin');
      await NativeFileSystem.remove(dest);
      await writePart(part, bytes);

      await NativeFileSystem.finalizeChunkedFile(part, 6, dest);

      expect(await NativeFileSystem.getFileSize(dest)).toBe(6);
      expect(await NativeFileSystem.fileExists(part)).toBe(false);
      expect(await base64Of(dest)).toBe(toBase64(bytes.slice(0, 6)));

      await NativeFileSystem.remove(dest);
    });

    test('should keep content when length equals the file size', async () => {
      NativeFileSystem.setEncryptionEnabled(false);
      const part = pathOf('finalize-b.part');
      const dest = pathOf('finalize-b.bin');
      await NativeFileSystem.remove(dest);
      await writePart(part, bytes);

      await NativeFileSystem.finalizeChunkedFile(part, bytes.length, dest);

      expect(await base64Of(dest)).toBe(toBase64(bytes));

      await NativeFileSystem.remove(dest);
    });

    test('should reject when the file is shorter than length', async () => {
      NativeFileSystem.setEncryptionEnabled(false);
      const part = pathOf('finalize-c.part');
      const dest = pathOf('finalize-c.bin');
      await NativeFileSystem.remove(dest);
      await writePart(part, bytes);

      await expectRejects(
        NativeFileSystem.finalizeChunkedFile(part, 11, dest),
        'shorter'
      );

      expect(await NativeFileSystem.getFileSize(part)).toBe(bytes.length);
      expect(await NativeFileSystem.fileExists(dest)).toBe(false);

      await NativeFileSystem.remove(part);
    });

    test('should reject when the source does not exist', async () => {
      NativeFileSystem.setEncryptionEnabled(false);
      const part = pathOf('finalize-d.part');
      const dest = pathOf('finalize-d.bin');
      await NativeFileSystem.remove(part);
      await NativeFileSystem.remove(dest);

      await expectRejects(
        NativeFileSystem.finalizeChunkedFile(part, 1, dest),
        'File does not exist'
      );

      expect(await NativeFileSystem.fileExists(dest)).toBe(false);
    });

    test('should reject non white listed paths', async () => {
      NativeFileSystem.setEncryptionEnabled(false);
      const part = pathOf('finalize-e.part');
      await writePart(part, bytes);

      await expectRejects(
        NativeFileSystem.finalizeChunkedFile(
          'invalid-path.part',
          1,
          pathOf('finalize-e.bin')
        ),
        notWhiteListedMessage
      );
      await expectRejects(
        NativeFileSystem.finalizeChunkedFile(part, 1, 'invalid-path.bin'),
        notWhiteListedMessage
      );

      await NativeFileSystem.remove(part);
    });

    test('should reject an invalid length', async () => {
      NativeFileSystem.setEncryptionEnabled(false);
      const part = pathOf('finalize-f.part');
      await writePart(part, bytes);

      await expectRejects(
        NativeFileSystem.finalizeChunkedFile(
          part,
          -1,
          pathOf('finalize-f.bin')
        ),
        'Invalid length'
      );
      expect(await NativeFileSystem.getFileSize(part)).toBe(bytes.length);

      await NativeFileSystem.remove(part);
    });

    test('should replace an existing destination', async () => {
      NativeFileSystem.setEncryptionEnabled(false);
      const part = pathOf('finalize-g.part');
      const dest = pathOf('finalize-g.bin');
      await NativeFileSystem.remove(dest);
      await NativeFileSystem.writeChunkBase64(
        toBase64([9, 9, 9, 9, 9, 9, 9]),
        dest,
        0
      );
      await writePart(part, bytes);

      await NativeFileSystem.finalizeChunkedFile(part, 4, dest);

      expect(await base64Of(dest)).toBe(toBase64(bytes.slice(0, 4)));

      await NativeFileSystem.remove(dest);
    });

    test('should produce a readable file when encryption is enabled', async () => {
      NativeFileSystem.setEncryptionEnabled(true);
      const part = pathOf('finalize-h.part');
      const dest = pathOf('finalize-h.bin');
      await NativeFileSystem.remove(dest);
      await writePart(part, bytes);

      await NativeFileSystem.finalizeChunkedFile(part, 8, dest);

      expect(await base64Of(dest)).toBe(toBase64(bytes.slice(0, 8)));
      const size = await NativeFileSystem.getFileSize(dest);
      if (Platform.OS === 'android') {
        // Stored as ciphertext, which is larger than the plaintext
        expect(size).toBeGreaterThan(8);
      } else {
        expect(size).toBe(8);
      }

      await NativeFileSystem.remove(dest);
    });

    test('should replace an existing encrypted destination when encryption is enabled', async () => {
      NativeFileSystem.setEncryptionEnabled(true);
      const part1 = pathOf('finalize-j1.part');
      const part2 = pathOf('finalize-j2.part');
      const dest = pathOf('finalize-j.bin');
      await NativeFileSystem.remove(dest);
      await writePart(part1, [9, 9, 9, 9, 9, 9, 9, 9, 9]);
      await NativeFileSystem.finalizeChunkedFile(part1, 9, dest);
      await writePart(part2, bytes);

      await NativeFileSystem.finalizeChunkedFile(part2, 7, dest);

      expect(await base64Of(dest)).toBe(toBase64(bytes.slice(0, 7)));
      expect(await NativeFileSystem.fileExists(part2)).toBe(false);

      await NativeFileSystem.remove(dest);
    });

    test('should reject a second finalize call', async () => {
      NativeFileSystem.setEncryptionEnabled(false);
      const part = pathOf('finalize-i.part');
      const dest = pathOf('finalize-i.bin');
      await NativeFileSystem.remove(dest);
      await writePart(part, bytes);

      await NativeFileSystem.finalizeChunkedFile(part, 5, dest);

      await expectRejects(
        NativeFileSystem.finalizeChunkedFile(part, 5, dest),
        'File does not exist'
      );

      await NativeFileSystem.remove(dest);
    });
  });

  describe('API methods exist', () => {
    test('should have read method', () => {
      expect(typeof NativeFileSystem.read).toBe('function');
    });

    test('should have readAsDataURL method', () => {
      expect(typeof NativeFileSystem.readAsDataURL).toBe('function');
    });

    test('should have readAsText method', () => {
      expect(typeof NativeFileSystem.readAsText).toBe('function');
    });

    test('should have save method', () => {
      expect(typeof NativeFileSystem.save).toBe('function');
    });

    test('should have getFileSize method', () => {
      expect(typeof NativeFileSystem.getFileSize).toBe('function');
    });

    test('should have saveBase64 method', () => {
      expect(typeof NativeFileSystem.saveBase64).toBe('function');
    });

    test('should have writeChunk method', () => {
      expect(typeof NativeFileSystem.writeChunk).toBe('function');
    });

    test('should have writeChunkBase64 method', () => {
      expect(typeof NativeFileSystem.writeChunkBase64).toBe('function');
    });

    test('should have finalizeChunkedFile method', () => {
      expect(typeof NativeFileSystem.finalizeChunkedFile).toBe('function');
    });
  });
});
