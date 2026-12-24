import XCTest
@testable import MendixNative

final class NativeFsFinalizeTests: XCTestCase {

    private var directory: String!

    override func setUp() {
        super.setUp()
        directory = NSTemporaryDirectory() + "finalize-\(UUID().uuidString)"
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        NativeFsModule.setEncryptionEnabled(false)
    }

    override func tearDown() {
        NativeFsModule.setEncryptionEnabled(false)
        try? FileManager.default.removeItem(atPath: directory)
        super.tearDown()
    }

    private func path(_ name: String) -> String {
        return "\(directory!)/\(name)"
    }

    private func write(_ bytes: [UInt8], to path: String) {
        FileManager.default.createFile(atPath: path, contents: Data(bytes))
    }

    private func finalize(_ source: String, _ length: Double, _ destination: String) -> (resolved: Bool, code: String?) {
        var result: (resolved: Bool, code: String?) = (false, nil)
        NativeFsModule().finalizeChunkedFile(
            source,
            length: length,
            destinationPath: destination,
            resolve: { _ in result = (true, nil) },
            reject: { code, _, _ in result = (false, code) }
        )
        return result
    }

    func testTruncatesLongerFileAndMovesIt() {
        let part = path("a.part"), dest = path("final.bin")
        write([1, 2, 3, 4, 5, 6, 7, 8, 9, 10], to: part)

        XCTAssertTrue(finalize(part, 6, dest).resolved)

        XCTAssertEqual(try? Data(contentsOf: URL(fileURLWithPath: dest)), Data([1, 2, 3, 4, 5, 6]))
        XCTAssertFalse(FileManager.default.fileExists(atPath: part))
    }

    func testZeroLengthIsValid() {
        let part = path("a.part"), dest = path("final.bin")
        write([1, 2, 3], to: part)

        XCTAssertTrue(finalize(part, 0, dest).resolved)

        XCTAssertEqual(try? Data(contentsOf: URL(fileURLWithPath: dest)), Data())
    }

    func testRejectsShorterFileAndLeavesSourceUnchanged() {
        let part = path("a.part"), dest = path("final.bin")
        write([1, 2, 3], to: part)

        let result = finalize(part, 5, dest)

        XCTAssertFalse(result.resolved)
        XCTAssertEqual(result.code, "ERROR_READ_FAILED")
        XCTAssertEqual(try? Data(contentsOf: URL(fileURLWithPath: part)), Data([1, 2, 3]))
        XCTAssertFalse(FileManager.default.fileExists(atPath: dest))
    }

    func testRejectsMissingSource() {
        let result = finalize(path("missing.part"), 1, path("final.bin"))

        XCTAssertFalse(result.resolved)
        XCTAssertEqual(result.code, "ERROR_READ_FAILED")
        XCTAssertFalse(FileManager.default.fileExists(atPath: path("final.bin")))
    }

    func testReplacesExistingDestination() {
        let part = path("a.part"), dest = path("final.bin")
        write([1, 2, 3], to: part)
        write([9, 9, 9, 9, 9], to: dest)

        XCTAssertTrue(finalize(part, 3, dest).resolved)

        XCTAssertEqual(try? Data(contentsOf: URL(fileURLWithPath: dest)), Data([1, 2, 3]))
    }

    func testRejectsInvalidLength() {
        let part = path("a.part")
        write([1, 2, 3], to: part)

        XCTAssertEqual(finalize(part, -1, path("final.bin")).code, "ERROR_INVALID_ARGUMENT")
        XCTAssertEqual(finalize(part, Double.nan, path("final.bin")).code, "ERROR_INVALID_ARGUMENT")
        XCTAssertEqual(finalize(part, 1.5, path("final.bin")).code, "ERROR_INVALID_ARGUMENT")
    }

    func testRejectsSameSourceAndDestination() {
        let part = path("a.part")
        write([1, 2, 3], to: part)

        XCTAssertEqual(finalize(part, 3, part).code, "ERROR_INVALID_ARGUMENT")
        XCTAssertTrue(FileManager.default.fileExists(atPath: part))
    }

    func testRejectsSameFileReachedThroughSymlink() throws {
        let part = path("a.part")
        write([1, 2, 3], to: part)
        let link = path("link")
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: directory)

        let result = finalize(part, 3, "\(link)/a.part")

        XCTAssertEqual(result.code, "ERROR_INVALID_ARGUMENT")
        XCTAssertEqual(try? Data(contentsOf: URL(fileURLWithPath: part)), Data([1, 2, 3]))
    }

    func testRejectsSameFileThroughPrivateVarAlias() {
        // On Darwin /var is a symlink to /private/var; both spell the same file.
        guard directory.hasPrefix("/var/") else { return }
        let part = path("a.part")
        write([1, 2, 3], to: part)

        let result = finalize(part, 3, "/private" + part)

        XCTAssertEqual(result.code, "ERROR_INVALID_ARGUMENT")
        XCTAssertTrue(FileManager.default.fileExists(atPath: part))
    }

    func testReplacingDestinationLeavesNoPartFileAndKeepsNewContentWithEncryption() throws {
        let part = path("a.part"), dest = path("final.bin")
        write([1, 2, 3, 4], to: part)
        write([9, 9, 9, 9, 9, 9], to: dest)
        NativeFsModule.setEncryptionEnabled(true)

        XCTAssertTrue(finalize(part, 4, dest).resolved)

        XCTAssertEqual(try? Data(contentsOf: URL(fileURLWithPath: dest)), Data([1, 2, 3, 4]))
        XCTAssertFalse(FileManager.default.fileExists(atPath: part))
        #if !targetEnvironment(simulator)
        let attributes = try FileManager.default.attributesOfItem(atPath: dest)
        XCTAssertEqual(attributes[.protectionKey] as? FileProtectionType, .complete)
        #endif
    }

    func testRejectsNonWhitelistedPaths() {
        let part = path("a.part")
        write([1, 2, 3], to: part)

        XCTAssertEqual(finalize("/etc/hosts", 1, path("final.bin")).code, "INVALID_PATH")
        XCTAssertEqual(finalize(part, 1, "/etc/final.bin").code, "INVALID_PATH")
    }

    func testAppliesCompleteFileProtectionWhenEncryptionEnabled() throws {
        let part = path("a.part"), dest = path("final.bin")
        write([1, 2, 3, 4], to: part)
        NativeFsModule.setEncryptionEnabled(true)

        XCTAssertTrue(finalize(part, 4, dest).resolved)

        let attributes = try FileManager.default.attributesOfItem(atPath: dest)
        #if targetEnvironment(simulator)
        // The simulator does not persist data protection classes; only verify the call succeeded.
        XCTAssertEqual(attributes[.size] as? UInt64, 4)
        #else
        XCTAssertEqual(attributes[.protectionKey] as? FileProtectionType, .complete)
        #endif
    }

    func testWriteChunkBase64RejectsNegativeOffset() {
        var code: String?
        NativeFsModule().writeChunkBase64(
            "AQID",
            filePath: path("a.part"),
            offset: -1,
            resolve: { _ in },
            reject: { c, _, _ in code = c }
        )

        XCTAssertEqual(code, "ERROR_INVALID_ARGUMENT")
    }

    func testWriteChunkBase64RejectsNaNOffset() {
        var code: String?
        NativeFsModule().writeChunkBase64(
            "AQID",
            filePath: path("a.part"),
            offset: Double.nan,
            resolve: { _ in },
            reject: { c, _, _ in code = c }
        )

        XCTAssertEqual(code, "ERROR_INVALID_ARGUMENT")
    }

    func testWriteChunkBase64RejectsOffsetPastEndOfMissingFile() {
        var code: String?
        NativeFsModule().writeChunkBase64(
            "AQID",
            filePath: path("missing.part"),
            offset: 1,
            resolve: { _ in },
            reject: { c, _, _ in code = c }
        )

        XCTAssertEqual(code, "ERROR_INVALID_ARGUMENT")
        XCTAssertFalse(FileManager.default.fileExists(atPath: path("missing.part")))
    }

    func testWriteChunkBase64RejectsOffsetPastEndOfFile() throws {
        let part = path("a.part")
        try Data([1, 2, 3]).write(to: URL(fileURLWithPath: part))

        var code: String?
        NativeFsModule().writeChunkBase64(
            "AQID",
            filePath: part,
            offset: 4,
            resolve: { _ in },
            reject: { c, _, _ in code = c }
        )

        XCTAssertEqual(code, "ERROR_INVALID_ARGUMENT")
        XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: part)), Data([1, 2, 3]))
    }

    func testWriteChunkBase64AppendsAtEndOfFile() throws {
        let part = path("a.part")
        try Data([1, 2, 3]).write(to: URL(fileURLWithPath: part))

        var resolved = false
        NativeFsModule().writeChunkBase64(
            "BAUG",
            filePath: part,
            offset: 3,
            resolve: { _ in resolved = true },
            reject: { _, _, _ in }
        )

        XCTAssertTrue(resolved)
        XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: part)), Data([1, 2, 3, 4, 5, 6]))
    }
}
