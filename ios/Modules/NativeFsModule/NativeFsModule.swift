import Foundation
import React

@objcMembers
public class NativeFsModule: NSObject {
    
    private static var encryptionEnabled = false
    
    // Error constants
    private static let ERROR_SAVE_FAILED = "ERROR_SAVE_FAILED"
    private static let ERROR_READ_FAILED = "ERROR_READ_FAILED"
    private static let ERROR_MOVE_FAILED = "ERROR_MOVE_FAILED"
    private static let ERROR_DELETE_FAILED = "ERROR_DELETE_FAILED"
    private static let ERROR_SERIALIZATION_FAILED = "ERROR_SERIALIZATION_FAILED"
    private static let ERROR_INVALID_ARGUMENT = "ERROR_INVALID_ARGUMENT"
    private static let INVALID_PATH = "INVALID_PATH"
    
    private static let NativeFsErrorDomain = "com.mendix.mendixnative.nativefsmodule"
    
    private let blobManager: RCTBlobManager?
    
    public init(blobManager: RCTBlobManager?) {
        self.blobManager = blobManager
        super.init()
    }
    
    public override convenience init() {
        self.init(blobManager: nil)
    }
    
    public static func setEncryptionEnabled(_ enabled: Bool) {
        encryptionEnabled = enabled
    }
    
    private static func formatError(_ message: String) -> String {
        return "\(String(describing: NativeFsModule.self)): \(message)"
    }
    
    private func getBlobManager() -> RCTBlobManager? {
        guard let blobManager else {
            NSLog("NativeFsModule: Failed to get RCTBlobManager")
            return nil
        }
        return blobManager
    }
    
    private func readBlobRefAsData(_ blob: [String: Any]) -> Data? {
        guard let data = getBlobManager()?.resolve(blob) else {
            NSLog("NativeFsModule: Failed to resolve blob")
            return nil
        }
        return data
    }
    
    private func readDataAsBlobRef(_ data: Data) -> [String: Any]? {
        guard let blobId = getBlobManager()?.store(data) else {
            NSLog("NativeFsModule: Failed to store data as blob")
            return nil
        }
        return [
            "blobId": blobId as Any,
            "offset": 0,
            "length": data.count
        ]
    }
    
    static func readData(_ filePath: String) -> Data? {
        guard FileManager.default.fileExists(atPath: filePath) else {
            return nil
        }
        
        do {
            return try Data(contentsOf: URL(fileURLWithPath: filePath), options: .mappedRead)
        } catch {
            return nil
        }
    }
    
    static func readJson(_ filePath: String) throws -> [String: Any]? {
        guard let data = readData(filePath) else {
            return nil
        }
        let result = try JSONSerialization.jsonObject(with: data, options: .mutableContainers)
        return result as? [String: Any]
    }
    
    static func save(_ data: Data, filepath: String) throws {
        let directoryURL = URL(fileURLWithPath: (filepath as NSString).deletingLastPathComponent)
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true, attributes: nil)
        let options: Data.WritingOptions = encryptionEnabled ? [.atomic, .completeFileProtection] : .atomic
        try data.write(to: URL(fileURLWithPath: filepath), options: options)
    }
    
    static func move(_ filepath: String, newPath: String) throws {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: filepath) else {
            throw NSError(domain: NativeFsErrorDomain, code: -1, userInfo: [NSLocalizedDescriptionKey: "File does not exist"])
        }
        let directoryURL = URL(fileURLWithPath: (newPath as NSString).deletingLastPathComponent)
        try fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true, attributes: nil)
        try fileManager.moveItem(atPath: filepath, toPath: newPath)
    }
    
    static func remove(_ filepath: String) throws {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: filepath) else {
            NSLog("Trying to delete non-existing file: \(filepath)")
            return
        }
        try fileManager.removeItem(atPath: filepath)
    }
    
    /// Returns the value as a byte count/offset, or nil when it is not a finite, non-negative
    /// integer within JS safe-integer range (so `UInt64(value)` can never trap).
    private static func byteCount(_ value: Double) -> UInt64? {
        guard value.isFinite,
              value >= 0,
              value.rounded(.towardZero) == value,
              value <= 9007199254740991 else {
            return nil
        }
        return UInt64(value)
    }
    
    private static func standardizedPath(_ path: String) -> String {
        return URL(fileURLWithPath: path).standardizedFileURL.path
    }
    
    /// Like `standardizedPath` but also resolves symlinks (e.g. `/var` vs `/private/var`), so the
    /// same file reached through two spellings compares equal.
    private static func resolvedPath(_ path: String) -> String {
        return URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL.path
    }

    static func ensureWhiteListedPath(_ paths: [String]) throws {
        let documentsPath = NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true).first ?? ""
        let cachesPath = NSSearchPathForDirectoriesInDomains(.cachesDirectory, .userDomainMask, true).first ?? ""
        let tempPath = (NSTemporaryDirectory() as NSString).standardizingPath
        
        let allowedRoots = [documentsPath, cachesPath, tempPath].filter { !$0.isEmpty }.map(standardizedPath)
        
        for path in paths {
            // Standardize first so "../" can't escape a root, and require a "/" boundary so a
            // sibling like "<Documents>Evil" doesn't match "<Documents>".
            let standardized = standardizedPath(path)
            let isAllowed = path.hasPrefix("/") && allowedRoots.contains { root in
                standardized == root || standardized.hasPrefix(root + "/")
            }
            if !isAllowed {
                throw NSError(
                    domain: NativeFsErrorDomain,
                    code: 999,
                    userInfo: [NSLocalizedDescriptionKey: "The path \(path) does not point to the documents directory"]
                )
            }
        }
    }
    
    static func list(_ dirPath: String) -> [String] {
        guard let enumerator = FileManager.default.enumerator(atPath: dirPath) else {
            return []
        }
        return enumerator.allObjects as? [String] ?? []
    }
    
    // MARK: - React Native Bridge Methods
    
    public func setEncryptionEnabled(_ enabled: Bool) {
        NativeFsModule.setEncryptionEnabled(enabled)
    }
    
    public func save(
        _ blob: [String: Any],
        filepath: String,
        resolve: @escaping RCTPromiseResolveBlock,
        reject: @escaping RCTPromiseRejectBlock
    ) {
        
        guard isWhiteListedPath(filepath, reject: reject) else { return }
        
        guard let data = readBlobRefAsData(blob) else {
            reject(NativeFsModule.ERROR_READ_FAILED, NativeFsModule.formatError("Failed to read blob"), nil)
            return
        }
        
        do {
            try NativeFsModule.save(data, filepath: filepath)
            resolve(nil)
        } catch {
            reject(NativeFsModule.ERROR_SAVE_FAILED, NativeFsModule.formatError("Save failed"), error)
        }
    }
    
    public func read(_ filepath: String,
                     resolve: @escaping RCTPromiseResolveBlock,
                     reject: @escaping RCTPromiseRejectBlock) {
        
        guard isWhiteListedPath(filepath, reject: reject) else { return }
        
        guard let data = NativeFsModule.readData(filepath) else {
            resolve(nil)
            return
        }
        
        guard let blob = readDataAsBlobRef(data) else {
            reject(NativeFsModule.ERROR_READ_FAILED, NativeFsModule.formatError("Failed to create blob"), nil)
            return
        }
        
        resolve(blob)
    }
    
    public func move(_ filepath: String,
                     newPath: String,
                     resolve: @escaping RCTPromiseResolveBlock,
                     reject: @escaping RCTPromiseRejectBlock) {
        
        guard isWhiteListedPath(filepath, newPath, reject: reject) else { return }
        
        do {
            try NativeFsModule.move(filepath, newPath: newPath)
            resolve(nil)
        } catch {
            reject(NativeFsModule.ERROR_MOVE_FAILED, NativeFsModule.formatError("Failed to move file"), error)
        }
    }
    
    public func remove(_ filepath: String, resolve: @escaping RCTPromiseResolveBlock, reject: @escaping RCTPromiseRejectBlock) {
        
        guard isWhiteListedPath(filepath, reject: reject) else { return }
        
        do {
            try NativeFsModule.remove(filepath)
            resolve(nil)
        } catch {
            reject(NativeFsModule.ERROR_DELETE_FAILED, NativeFsModule.formatError("Failed to delete file"), error)
        }
    }
    
    public func list(_ dirPath: String,
                     resolve: @escaping RCTPromiseResolveBlock,
                     reject: @escaping RCTPromiseRejectBlock) {
        
        guard isWhiteListedPath(dirPath, reject: reject) else { return }
        
        resolve(NativeFsModule.list(dirPath))
    }
    
    public func readAsDataURL(_ filePath: String,
                              resolve: @escaping RCTPromiseResolveBlock,
                              reject: @escaping RCTPromiseRejectBlock) {
        
        guard isWhiteListedPath(filePath, reject: reject) else { return }
        
        guard let data = NativeFsModule.readData(filePath) else {
            resolve(nil)
            return
        }
        
        let base64String = data.base64EncodedString()
        let dataURL = "data:application/octet-stream;base64,\(base64String)"
        resolve(dataURL)
    }
    
    public func readAsText(_ filePath: String,
                           resolve: @escaping RCTPromiseResolveBlock,
                           reject: @escaping RCTPromiseRejectBlock) {
        
        guard isWhiteListedPath(filePath, reject: reject) else { return }
        
        guard let data = NativeFsModule.readData(filePath),
              let text = String(data: data, encoding: .utf8) else {
            reject(NativeFsModule.ERROR_READ_FAILED, NativeFsModule.formatError("Failed to read file as text"), nil)
            return
        }
        
        resolve(text)
    }
    
    public func fileExists(_ filepath: String,
                           resolve: @escaping RCTPromiseResolveBlock,
                           reject: @escaping RCTPromiseRejectBlock) {
        guard isWhiteListedPath(filepath, reject: reject) else { return }
        
        let exists = FileManager.default.fileExists(atPath: filepath)
        resolve(NSNumber(value: exists))
    }
    
    public func readJson(_ filepath: String,
                         resolve: @escaping RCTPromiseResolveBlock,
                         reject: @escaping RCTPromiseRejectBlock) {
        
        guard isWhiteListedPath(filepath, reject: reject) else { return }
        
        do {
            let data = try NativeFsModule.readJson(filepath)
            resolve(data)
        } catch {
            reject(NativeFsModule.ERROR_SERIALIZATION_FAILED, NativeFsModule.formatError("Failed to deserialize JSON"), error)
        }
    }
    
    public func writeJson(_ data: [String: Any],
                          filepath: String,
                          resolve: @escaping RCTPromiseResolveBlock,
                          reject: @escaping RCTPromiseRejectBlock) {
        
        guard isWhiteListedPath(filepath, reject: reject) else { return }
        
        var jsonData: Data
        do {
            jsonData = try JSONSerialization.data(withJSONObject: data, options: .prettyPrinted)
        } catch {
            reject(NativeFsModule.ERROR_SERIALIZATION_FAILED, NativeFsModule.formatError("Failed to serialize JSON"), error)
            return
        }
        
        do {
            try NativeFsModule.save(jsonData, filepath: filepath)
            resolve(nil)
        } catch {
            reject(NativeFsModule.ERROR_SAVE_FAILED, NativeFsModule.formatError("Failed to write JSON"), error)
        }
    }
    
    public func getFileSize(_ filePath: String,
                            resolve: @escaping RCTPromiseResolveBlock,
                            reject: @escaping RCTPromiseRejectBlock) {

        guard isWhiteListedPath(filePath, reject: reject) else { return }

        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: filePath) else {
            reject(NativeFsModule.ERROR_READ_FAILED, NativeFsModule.formatError("File does not exist"), nil)
            return
        }

        do {
            let attributes = try fileManager.attributesOfItem(atPath: filePath)
            guard let size = (attributes[.size] as? NSNumber)?.uint64Value else {
                reject(NativeFsModule.ERROR_READ_FAILED, NativeFsModule.formatError("Failed to get file size"), nil)
                return
            }
            resolve(NSNumber(value: size))
        } catch {
            reject(NativeFsModule.ERROR_READ_FAILED, NativeFsModule.formatError("Failed to get file size"), error)
        }
    }

    public func writeChunk(_ blob: [String: Any],
                           filePath: String,
                           offset: Double,
                           resolve: @escaping RCTPromiseResolveBlock,
                           reject: @escaping RCTPromiseRejectBlock) {

        guard isWhiteListedPath(filePath, reject: reject) else { return }

        guard let data = readBlobRefAsData(blob) else {
            reject(NativeFsModule.ERROR_READ_FAILED, NativeFsModule.formatError("Failed to read blob"), nil)
            return
        }

        writeChunkData(data, filePath: filePath, offset: offset, resolve: resolve, reject: reject)
    }

    public func saveBase64(_ base64: String,
                           filepath: String,
                           resolve: @escaping RCTPromiseResolveBlock,
                           reject: @escaping RCTPromiseRejectBlock) {

        guard isWhiteListedPath(filepath, reject: reject) else { return }

        guard let data = Data(base64Encoded: base64) else {
            reject(NativeFsModule.ERROR_READ_FAILED, NativeFsModule.formatError("Invalid base64 string"), nil)
            return
        }

        do {
            try NativeFsModule.save(data, filepath: filepath)
            resolve(nil)
        } catch {
            reject(NativeFsModule.ERROR_SAVE_FAILED, NativeFsModule.formatError("Save failed"), error)
        }
    }

    public func writeChunkBase64(_ base64: String,
                                 filePath: String,
                                 offset: Double,
                                 resolve: @escaping RCTPromiseResolveBlock,
                                 reject: @escaping RCTPromiseRejectBlock) {

        guard isWhiteListedPath(filePath, reject: reject) else { return }

        guard let data = Data(base64Encoded: base64) else {
            reject(NativeFsModule.ERROR_READ_FAILED, NativeFsModule.formatError("Invalid base64 string"), nil)
            return
        }

        writeChunkData(data, filePath: filePath, offset: offset, resolve: resolve, reject: reject)
    }

    private func writeChunkData(_ data: Data,
                                filePath: String,
                                offset: Double,
                                resolve: @escaping RCTPromiseResolveBlock,
                                reject: @escaping RCTPromiseRejectBlock) {

        guard let byteOffset = NativeFsModule.byteCount(offset) else {
            reject(NativeFsModule.ERROR_INVALID_ARGUMENT, NativeFsModule.formatError("Invalid offset"), nil)
            return
        }

        let fileManager = FileManager.default

        // Reject a stale resume offset instead of leaving a zero-filled gap; a missing file has size 0.
        var currentSize: UInt64 = 0
        if fileManager.fileExists(atPath: filePath) {
            guard let attributes = try? fileManager.attributesOfItem(atPath: filePath),
                  let size = (attributes[.size] as? NSNumber)?.uint64Value else {
                reject(NativeFsModule.ERROR_SAVE_FAILED, NativeFsModule.formatError("Failed to get file size"), nil)
                return
            }
            currentSize = size
        }
        guard byteOffset <= currentSize else {
            reject(NativeFsModule.ERROR_INVALID_ARGUMENT,
                   NativeFsModule.formatError("Offset \(byteOffset) is beyond the end of the file (\(currentSize) bytes)"),
                   nil)
            return
        }

        do {
            if !fileManager.fileExists(atPath: filePath) {
                let directoryURL = URL(fileURLWithPath: (filePath as NSString).deletingLastPathComponent)
                try fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true, attributes: nil)
                guard fileManager.createFile(atPath: filePath, contents: nil, attributes: nil) else {
                    reject(NativeFsModule.ERROR_SAVE_FAILED, NativeFsModule.formatError("Failed to create file"), nil)
                    return
                }
            }

            let fileHandle = try FileHandle(forWritingTo: URL(fileURLWithPath: filePath))
            defer { try? fileHandle.close() }

            try fileHandle.seek(toOffset: byteOffset)
            // The throwing API reports failures (e.g. disk full) instead of raising an
            // uncatchable NSFileHandleOperationException like the legacy write(_:).
            try fileHandle.write(contentsOf: data)

            resolve(nil)
        } catch {
            reject(NativeFsModule.ERROR_SAVE_FAILED, NativeFsModule.formatError("Failed to write chunk"), error)
        }
    }

    /// Completes a chunked download: truncates `filePath` to `length`, applies file protection when
    /// encryption is enabled and moves it to `destinationPath`. Only for files written via writeChunk.
    public func finalizeChunkedFile(_ filePath: String,
                                    length: Double,
                                    destinationPath: String,
                                    resolve: @escaping RCTPromiseResolveBlock,
                                    reject: @escaping RCTPromiseRejectBlock) {

        guard isWhiteListedPath(filePath, destinationPath, reject: reject) else { return }

        guard let expectedLength = NativeFsModule.byteCount(length) else {
            reject(NativeFsModule.ERROR_INVALID_ARGUMENT, NativeFsModule.formatError("Invalid length"), nil)
            return
        }

        guard NativeFsModule.resolvedPath(filePath) != NativeFsModule.resolvedPath(destinationPath) else {
            reject(NativeFsModule.ERROR_INVALID_ARGUMENT, NativeFsModule.formatError("Source and destination must differ"), nil)
            return
        }

        let fileManager = FileManager.default

        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: filePath, isDirectory: &isDirectory) else {
            reject(NativeFsModule.ERROR_READ_FAILED, NativeFsModule.formatError("File does not exist"), nil)
            return
        }
        guard !isDirectory.boolValue else {
            reject(NativeFsModule.ERROR_READ_FAILED, NativeFsModule.formatError("Path is not a file"), nil)
            return
        }

        let size: UInt64
        do {
            let attributes = try fileManager.attributesOfItem(atPath: filePath)
            guard let fileSize = (attributes[.size] as? NSNumber)?.uint64Value else {
                reject(NativeFsModule.ERROR_READ_FAILED, NativeFsModule.formatError("Failed to get file size"), nil)
                return
            }
            size = fileSize
        } catch {
            reject(NativeFsModule.ERROR_READ_FAILED, NativeFsModule.formatError("Failed to get file size"), error)
            return
        }
        guard size >= expectedLength else {
            reject(NativeFsModule.ERROR_READ_FAILED, NativeFsModule.formatError("File is shorter than the requested length"), nil)
            return
        }

        var destinationIsDirectory: ObjCBool = false
        let destinationExists = fileManager.fileExists(atPath: destinationPath, isDirectory: &destinationIsDirectory)
        guard !(destinationExists && destinationIsDirectory.boolValue) else {
            reject(NativeFsModule.ERROR_MOVE_FAILED, NativeFsModule.formatError("Destination is a directory"), nil)
            return
        }

        do {
            let fileHandle = try FileHandle(forWritingTo: URL(fileURLWithPath: filePath))
            defer { try? fileHandle.close() }
            try fileHandle.truncate(atOffset: expectedLength)
        } catch {
            reject(NativeFsModule.ERROR_SAVE_FAILED, NativeFsModule.formatError("Failed to finalize chunked file"), error)
            return
        }

        if NativeFsModule.encryptionEnabled {
            do {
                try fileManager.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: filePath)
            } catch {
                reject(NativeFsModule.ERROR_SAVE_FAILED, NativeFsModule.formatError("Failed to finalize chunked file"), error)
                return
            }
        }

        do {
            let directoryURL = URL(fileURLWithPath: (destinationPath as NSString).deletingLastPathComponent)
            try fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true, attributes: nil)
            // rename(2) atomically replaces an existing destination (a failure leaves both files
            // untouched) and keeps the inode, so the protection class set above carries over.
            guard Darwin.rename(filePath, destinationPath) == 0 else {
                throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: nil)
            }
            resolve(nil)
        } catch {
            reject(NativeFsModule.ERROR_MOVE_FAILED, NativeFsModule.formatError("Failed to move file"), error)
        }
    }

    private func isWhiteListedPath(_ paths: String..., reject: RCTPromiseRejectBlock) -> Bool {
        do {
            try NativeFsModule.ensureWhiteListedPath(paths)
            return true
        } catch let error {
            reject(NativeFsModule.INVALID_PATH, NativeFsModule.formatError("Path needs to be an absolute path to the apps accessible space."), error)
            return false
        }
    }
}

