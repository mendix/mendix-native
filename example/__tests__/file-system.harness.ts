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

  // Android encrypts file content itself (iOS relies on OS file protection, so its raw bytes are
  // always readable). With encryption switched off, reads return the raw bytes on disk, which
  // shows whether a file was stored encrypted.
  describe('encryption at rest (Android)', () => {
    const marker = 'plaintext-marker-1234567890';

    const rawContent = async (filePath: string) => {
      NativeFileSystem.setEncryptionEnabled(false);
      return NativeFileSystem.readAsText(filePath);
    };

    test('should keep an overwritten file encrypted', async () => {
      if (Platform.OS !== 'android') {
        return;
      }
      const filePath = NativeFileSystem.relativeToDocumentsAbsolutePath(
        'encrypted-overwrite.json'
      );
      await NativeFileSystem.remove(filePath);

      try {
        NativeFileSystem.setEncryptionEnabled(true);
        await NativeFileSystem.writeJson({ value: 'first' }, filePath);
        await NativeFileSystem.writeJson({ value: marker }, filePath);

        expect(await NativeFileSystem.readJson(filePath)).toEqual({
          value: marker,
        });
        expect(await rawContent(filePath)).not.toContain(marker);
      } finally {
        NativeFileSystem.setEncryptionEnabled(false);
        await NativeFileSystem.remove(filePath);
      }
    });

    test('should keep a file encrypted when saved for the first time', async () => {
      if (Platform.OS !== 'android') {
        return;
      }
      const filePath = NativeFileSystem.relativeToDocumentsAbsolutePath(
        'encrypted-first-save.json'
      );
      await NativeFileSystem.remove(filePath);

      try {
        NativeFileSystem.setEncryptionEnabled(true);
        await NativeFileSystem.writeJson({ value: marker }, filePath);

        expect(await NativeFileSystem.readJson(filePath)).toEqual({
          value: marker,
        });
        expect(await rawContent(filePath)).not.toContain(marker);
      } finally {
        NativeFileSystem.setEncryptionEnabled(false);
        await NativeFileSystem.remove(filePath);
      }
    });

    test('should keep a moved file encrypted', async () => {
      if (Platform.OS !== 'android') {
        return;
      }
      const filePath = NativeFileSystem.relativeToDocumentsAbsolutePath(
        'encrypted-move-source.json'
      );
      const movedPath = NativeFileSystem.relativeToDocumentsAbsolutePath(
        'encrypted-move-target.json'
      );
      await NativeFileSystem.remove(filePath);
      await NativeFileSystem.remove(movedPath);

      try {
        NativeFileSystem.setEncryptionEnabled(true);
        await NativeFileSystem.writeJson({ value: marker }, filePath);
        await NativeFileSystem.move(filePath, movedPath);

        expect(await NativeFileSystem.fileExists(filePath)).toBe(false);
        expect(await NativeFileSystem.readJson(movedPath)).toEqual({
          value: marker,
        });
        expect(await rawContent(movedPath)).not.toContain(marker);
      } finally {
        NativeFileSystem.setEncryptionEnabled(false);
        await NativeFileSystem.remove(filePath);
        await NativeFileSystem.remove(movedPath);
      }
    });

    test('should store plain content when encryption is disabled', async () => {
      if (Platform.OS !== 'android') {
        return;
      }
      const filePath = NativeFileSystem.relativeToDocumentsAbsolutePath(
        'unencrypted-save.json'
      );
      await NativeFileSystem.remove(filePath);

      try {
        NativeFileSystem.setEncryptionEnabled(false);
        await NativeFileSystem.writeJson({ value: marker }, filePath);

        // Confirms the raw read used above really exposes unencrypted content.
        expect(await rawContent(filePath)).toContain(marker);
      } finally {
        await NativeFileSystem.remove(filePath);
      }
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
  });
});
