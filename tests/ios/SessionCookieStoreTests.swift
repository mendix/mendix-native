import Foundation
import Security
import XCTest
@testable import MendixNative

final class SessionCookieStoreTests: XCTestCase {
    private let cookieName = "MOO2540-test-session"
    private var storageKey: String {
        (Bundle.main.bundleIdentifier ?? "com.mendix.app") + "sessionCookies"
    }

    private func cookie() throws -> HTTPCookie {
        try XCTUnwrap(HTTPCookie(properties: [
            .name: cookieName,
            .value: "test-session-value",
            .domain: "moo2540.invalid",
            .path: "/"
        ]))
    }

    private func persistAndWait() {
        let completed = expectation(description: "Cookie persistence completed")
        SessionCookieStore.persist { completed.fulfill() }
        wait(for: [completed], timeout: 5)
    }

    private func removeInMemoryCookies() {
        for cookie in HTTPCookieStorage.shared.cookies ?? [] {
            HTTPCookieStorage.shared.deleteCookie(cookie)
        }
    }

    override func setUp() {
        super.setUp()
        removeInMemoryCookies()
        SessionCookieStore.clear()
    }

    override func tearDown() {
        removeInMemoryCookies()
        SessionCookieStore.clear()
        super.tearDown()
    }

    func testPersistenceUsesDeviceOnlyAccessibilityAndRestoreKeepsCopy() throws {
        let original = try cookie()
        HTTPCookieStorage.shared.setCookie(original)
        persistAndWait()

        var result: CFTypeRef?
        let query = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrAccount: storageKey,
            kSecReturnAttributes: true
        ] as CFDictionary
        XCTAssertEqual(SecItemCopyMatching(query, &result), errSecSuccess)
        let attributes = try XCTUnwrap(result as? [String: Any])
        XCTAssertEqual(
            attributes[kSecAttrAccessible as String] as? String,
            kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String
        )

        removeInMemoryCookies()
        SessionCookieStore.restore()
        let restored = (HTTPCookieStorage.shared.cookies ?? []).filter { $0.name == cookieName }
        XCTAssertEqual(restored.count, 1)
        XCTAssertEqual(restored.first?.value, original.value)
        XCTAssertEqual(SessionCookieStore.get(key: storageKey)?.cookies.first?.value, original.value)

        // A kill before the next persist() must still find the session on relaunch.
        removeInMemoryCookies()
        SessionCookieStore.restore()
        XCTAssertEqual((HTTPCookieStorage.shared.cookies ?? []).filter { $0.name == cookieName }.count, 1)
        SessionCookieStore.restore()
        XCTAssertEqual((HTTPCookieStorage.shared.cookies ?? []).filter { $0.name == cookieName }.count, 1)
    }

    func testEmptyPersistenceAndExplicitClearRemoveStoredCopy() throws {
        HTTPCookieStorage.shared.setCookie(try cookie())
        persistAndWait()
        XCTAssertNotNil(SessionCookieStore.get(key: storageKey))
        removeInMemoryCookies()
        persistAndWait()
        XCTAssertNil(SessionCookieStore.get(key: storageKey))

        HTTPCookieStorage.shared.setCookie(try cookie())
        persistAndWait()
        SessionCookieStore.clear()
        XCTAssertNil(SessionCookieStore.get(key: storageKey))
    }

    func testPersistenceExcludesPersistentCookies() throws {
        let session = try cookie()
        let persistent = try XCTUnwrap(HTTPCookie(properties: [
            .name: "MOO2540-test-persistent",
            .value: "persistent-value",
            .domain: "moo2540.invalid",
            .path: "/",
            .expires: Date().addingTimeInterval(3600)
        ]))
        HTTPCookieStorage.shared.setCookie(session)
        HTTPCookieStorage.shared.setCookie(persistent)
        persistAndWait()

        let stored = try XCTUnwrap(SessionCookieStore.get(key: storageKey))
        XCTAssertEqual(stored.cookies.count, 1)
        XCTAssertEqual(stored.cookies.first?.name, cookieName)

        removeInMemoryCookies()
        HTTPCookieStorage.shared.setCookie(persistent)
        persistAndWait()
        XCTAssertNil(SessionCookieStore.get(key: storageKey))
    }

    func testLegacyCookieMigrationPreservesPayload() throws {
        let original = try cookie()
        let data = try NSKeyedArchiver.archivedData(withRootObject: [original], requiringSecureCoding: false)
        let attributes = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrAccount: storageKey,
            kSecValueData: data,
            kSecAttrAccessible: kSecAttrAccessibleWhenUnlocked
        ] as CFDictionary
        XCTAssertEqual(SecItemAdd(attributes, nil), errSecSuccess)
        let restored = try XCTUnwrap(SessionCookieStore.get(key: storageKey))
        XCTAssertTrue(restored.migrated)
        XCTAssertEqual(restored.cookies.first?.value, original.value)
        var result: CFTypeRef?
        let query = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrAccount: storageKey,
            kSecReturnData: true
        ] as CFDictionary
        XCTAssertEqual(SecItemCopyMatching(query, &result), errSecSuccess)
        XCTAssertEqual(result as? Data, data)
        let attributeQuery = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrAccount: storageKey,
            kSecReturnAttributes: true
        ] as CFDictionary
        XCTAssertEqual(SecItemCopyMatching(attributeQuery, &result), errSecSuccess)
        let migratedAttributes = try XCTUnwrap(result as? [String: Any])
        XCTAssertEqual(
            migratedAttributes[kSecAttrAccessible as String] as? String,
            kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String
        )
    }

    func testFailedMigrationStillRestoresCookies() throws {
        let original = try cookie()
        let data = try NSKeyedArchiver.archivedData(withRootObject: [original], requiringSecureCoding: false)
        var removed = false
        let restored = SessionCookieStore.get(
            key: storageKey,
            copyMatching: { _, output in
                output?.pointee = data as CFData
                return errSecSuccess
            },
            migrate: { _ in false },
            remove: { _ in removed = true }
        )
        XCTAssertEqual(restored?.migrated, false)
        XCTAssertFalse(removed)
        SessionCookieStore.restore(storage: HTTPCookieStorage.shared, read: { restored?.cookies })
        XCTAssertEqual((HTTPCookieStorage.shared.cookies ?? []).first { $0.name == cookieName }?.value, original.value)

        SessionCookieStore.restore(storage: HTTPCookieStorage.shared, read: { [original] })
        XCTAssertEqual((HTTPCookieStorage.shared.cookies ?? []).filter { $0.name == cookieName }.count, 1)
    }

    func testLockedAndMissingItemsAreNotMigratedOrDeleted() {
        for status in [errSecInteractionNotAllowed, errSecItemNotFound] {
            XCTAssertNil(SessionCookieStore.get(
                key: storageKey,
                copyMatching: { _, _ in status },
                migrate: { _ in
                    XCTFail("An inaccessible or absent item must not migrate")
                    return false
                },
                remove: { _ in XCTFail("An inaccessible or absent item must not be deleted") }
            ))
        }
    }

    func testCorruptArchiveKeepsExistingCleanupBehavior() {
        var removed = false
        XCTAssertNil(SessionCookieStore.get(
            key: storageKey,
            copyMatching: { _, output in
                output?.pointee = Data([0, 1, 2]) as CFData
                return errSecSuccess
            },
            migrate: { _ in
                XCTFail("Corrupt cookies must not migrate")
                return false
            },
            remove: { _ in removed = true }
        ))
        XCTAssertTrue(removed)
    }

    private func scopedCookie(
        _ name: String, domain: String, path: String = "/", persistent: Bool = false
    ) throws -> HTTPCookie {
        var properties: [HTTPCookiePropertyKey: Any] = [
            .name: name, .value: "test", .domain: domain, .path: path, .secure: "TRUE"
        ]
        if persistent {
            properties[.expires] = Date().addingTimeInterval(3600)
        }
        return try XCTUnwrap(HTTPCookie(properties: properties))
    }

    private func clearForUrlAndWait(_ url: String) throws {
        let completed = expectation(description: "Scoped cookie clearing completed")
        var outcome: Result<Void, Error>?
        SessionCookieStore.clearForUrl(url) { result in
            outcome = result
            completed.fulfill()
        }
        wait(for: [completed], timeout: 5)
        try XCTUnwrap(outcome).get()
    }

    func testScopedClearPreservesUnrelatedDurableAndPersistentCookies() throws {
        let matching = try [
            scopedCookie("host", domain: "app.moo2540.invalid"),
            scopedCookie("domain", domain: ".moo2540.invalid"),
            scopedCookie("persistent", domain: "app.moo2540.invalid", persistent: true)
        ]
        let unrelated = try [
            scopedCookie("project", domain: "other.moo2540.invalid"),
            scopedCookie("boundary", domain: "notmoo2540.invalid"),
            scopedCookie("child", domain: "child.app.moo2540.invalid"),
            scopedCookie("other-persistent", domain: "other.invalid", persistent: true)
        ]
        (matching + unrelated).forEach { HTTPCookieStorage.shared.setCookie($0) }
        persistAndWait()
        // A cookie only in the archive must survive too, not just the current in-memory snapshot.
        HTTPCookieStorage.shared.deleteCookie(unrelated[0])

        try clearForUrlAndWait("https://APP.moo2540.invalid:8443/runtime")
        XCTAssertEqual(
            Set((HTTPCookieStorage.shared.cookies ?? []).map(\.name)),
            Set(unrelated.dropFirst().map(\.name))
        )
        let archived = try XCTUnwrap(SessionCookieStore.get(key: storageKey))
        XCTAssertEqual(Set(archived.cookies.map(\.name)), Set(unrelated.prefix(3).map(\.name)))
        var attributes: CFTypeRef?
        XCTAssertEqual(SecItemCopyMatching([
            kSecClass: kSecClassGenericPassword, kSecAttrAccount: storageKey, kSecReturnAttributes: true
        ] as CFDictionary, &attributes), errSecSuccess)
        XCTAssertEqual(
            (attributes as? [String: Any])?[kSecAttrAccessible as String] as? String,
            kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String
        )
    }

    func testScopedClearSerializesWithPersistenceAndRemovesLastDurableCookie() throws {
        HTTPCookieStorage.shared.setCookie(try cookie())
        // Queue persist, clear, persist without waiting between them.
        SessionCookieStore.persist()
        let cleared = expectation(description: "Queued clear completed")
        SessionCookieStore.clearForUrl("https://moo2540.invalid") { result in
            if case .failure(let error) = result { XCTFail("\(error)") }
            cleared.fulfill()
        }
        persistAndWait()
        wait(for: [cleared], timeout: 5)
        XCTAssertNil(SessionCookieStore.get(key: storageKey))
        XCTAssertTrue((HTTPCookieStorage.shared.cookies ?? []).isEmpty)
    }

    func testScopedClearAcceptsAbsentArchiveAndDeletesPersistentCookies() throws {
        HTTPCookieStorage.shared.setCookie(try scopedCookie(
            "persistent", domain: "moo2540.invalid", persistent: true
        ))
        try clearForUrlAndWait("https://moo2540.invalid")
        XCTAssertTrue((HTTPCookieStorage.shared.cookies ?? []).isEmpty)
        try clearForUrlAndWait("https://moo2540.invalid")
    }

    func testScopedClearDomainBoundariesAndHostOnlyCookies() throws {
        let parent = try scopedCookie("parent", domain: ".moo2540.invalid")
        let hostOnly = try scopedCookie("host-only", domain: "moo2540.invalid")
        [parent, hostOnly].forEach { HTTPCookieStorage.shared.setCookie($0) }
        persistAndWait()

        try clearForUrlAndWait("https://notmoo2540.invalid")
        XCTAssertEqual(Set((HTTPCookieStorage.shared.cookies ?? []).map(\.name)), Set([parent.name, hostOnly.name]))
        try clearForUrlAndWait("https://child.moo2540.invalid")
        XCTAssertEqual((HTTPCookieStorage.shared.cookies ?? []).map(\.name), [hostOnly.name])
        XCTAssertEqual(SessionCookieStore.get(key: storageKey)?.cookies.map(\.name), [hostOnly.name])

        HTTPCookieStorage.shared.setCookie(parent)
        persistAndWait()
        try clearForUrlAndWait("https://moo2540.invalid")
        XCTAssertTrue((HTTPCookieStorage.shared.cookies ?? []).isEmpty)
        XCTAssertNil(SessionCookieStore.get(key: storageKey))
    }

    func testScopedClearDoesNotRewriteUnrelatedArchive() throws {
        let data = try NSKeyedArchiver.archivedData(withRootObject: [cookie()], requiringSecureCoding: false)
        try SessionCookieStore.clearForUrl(
            "https://other.invalid", key: storageKey, storage: .shared,
            copyMatching: { query, output in
                XCTAssertEqual(
                    (query as NSDictionary)[kSecUseAuthenticationUI] as? String,
                    kSecUseAuthenticationUIFail as String
                )
                output?.pointee = data as CFData
                return errSecSuccess
            },
            update: { _, _ in XCTFail("Unrelated archive must not be rewritten"); return errSecSuccess },
            remove: { _ in XCTFail("Unrelated archive must not be deleted"); return errSecSuccess }
        )
    }

    func testScopedClearMatchesProjectPathsInMemoryAndExistingArchive() throws {
        let matching = try [
            scopedCookie("root-auth", domain: "moo2540.invalid"),
            scopedCookie("project", domain: "moo2540.invalid", path: "/project"),
            scopedCookie("project-slash", domain: "moo2540.invalid", path: "/project/"),
            scopedCookie("exact", domain: "moo2540.invalid", path: "/project/runtime"),
            scopedCookie("domain-auth", domain: ".moo2540.invalid", path: "/project"),
            scopedCookie("persistent-auth", domain: "moo2540.invalid", path: "/project", persistent: true)
        ]
        let unrelated = try [
            scopedCookie("other-project", domain: "moo2540.invalid", path: "/other-project"),
            scopedCookie("prefix-boundary", domain: "moo2540.invalid", path: "/project-run"),
            scopedCookie("child", domain: "moo2540.invalid", path: "/project/runtime/child"),
            scopedCookie("case-sensitive", domain: "moo2540.invalid", path: "/Project"),
            scopedCookie("domain-other-project", domain: ".moo2540.invalid", path: "/other-project"),
            scopedCookie("other-host", domain: "other.invalid", path: "/project"),
            scopedCookie("persistent-other", domain: "moo2540.invalid", path: "/other-project", persistent: true)
        ]
        (matching + unrelated).forEach { HTTPCookieStorage.shared.setCookie($0) }
        persistAndWait()
        HTTPCookieStorage.shared.deleteCookie(unrelated[0])

        try clearForUrlAndWait("https://moo2540.invalid:8443/project/runtime?path=/other-project#fragment")
        XCTAssertEqual(
            Set((HTTPCookieStorage.shared.cookies ?? []).map(\.name)),
            Set(unrelated.dropFirst().map(\.name))
        )
        XCTAssertEqual(
            Set(try XCTUnwrap(SessionCookieStore.get(key: storageKey)).cookies.map(\.name)),
            Set(unrelated.filter { $0.expiresDate == nil }.map(\.name))
        )
    }

    func testScopedClearUsesSlashBoundariesAndEncodedPaths() throws {
        for requestPath in ["/project-two", "/project%2Fother/runtime", "/Project/runtime"] {
            let original = try scopedCookie("project", domain: "moo2540.invalid", path: "/project")
            HTTPCookieStorage.shared.setCookie(original)
            persistAndWait()
            try clearForUrlAndWait("https://moo2540.invalid" + requestPath)
            XCTAssertEqual((HTTPCookieStorage.shared.cookies ?? []).map(\.name), [original.name])
            XCTAssertEqual(SessionCookieStore.get(key: storageKey)?.cookies.map(\.name), [original.name])
            removeInMemoryCookies()
            SessionCookieStore.clear()
        }

        let trailingSlash = try scopedCookie("trailing-slash", domain: "moo2540.invalid", path: "/project/")
        HTTPCookieStorage.shared.setCookie(trailingSlash)
        try clearForUrlAndWait("https://moo2540.invalid/project")
        XCTAssertEqual((HTTPCookieStorage.shared.cookies ?? []).map(\.name), [trailingSlash.name])
        try clearForUrlAndWait("https://moo2540.invalid/project/")
        XCTAssertTrue((HTTPCookieStorage.shared.cookies ?? []).isEmpty)

        let encoded = try scopedCookie("encoded", domain: "moo2540.invalid", path: "/project%2Fother")
        HTTPCookieStorage.shared.setCookie(encoded)
        try clearForUrlAndWait("https://moo2540.invalid/project%2Fother/runtime")
        XCTAssertTrue((HTTPCookieStorage.shared.cookies ?? []).isEmpty)
    }

    func testPendingPersistenceCannotResurrectScopedSessionOrPersistentCookies() throws {
        let session = try scopedCookie("session", domain: "moo2540.invalid", path: "/project")
        let auth = try scopedCookie("auth", domain: "moo2540.invalid", persistent: true)
        let unrelated = try [
            scopedCookie("other-session", domain: "moo2540.invalid", path: "/other-project"),
            scopedCookie("other-auth", domain: "moo2540.invalid", path: "/other-project", persistent: true)
        ]
        ([session, auth] + unrelated).forEach { HTTPCookieStorage.shared.setCookie($0) }
        let persisting = expectation(description: "First persistence is holding the queue")
        let resume = DispatchSemaphore(value: 0)
        SessionCookieStore.persist {
            persisting.fulfill()
            if resume.wait(timeout: .now() + 5) != .success {
                XCTFail("Persistence queue was not released")
            }
        }
        wait(for: [persisting], timeout: 5)
        let cleared = expectation(description: "Clear completed before next persistence")
        SessionCookieStore.clearForUrl("https://moo2540.invalid/project/runtime") { result in
            if case .failure(let error) = result { XCTFail("\(error)") }
            cleared.fulfill()
        }
        let persisted = expectation(description: "Next persistence completed")
        SessionCookieStore.persist { persisted.fulfill() }
        resume.signal()
        wait(for: [cleared, persisted], timeout: 5, enforceOrder: true)
        XCTAssertEqual(Set((HTTPCookieStorage.shared.cookies ?? []).map(\.name)), Set(unrelated.map(\.name)))
        XCTAssertEqual(SessionCookieStore.get(key: storageKey)?.cookies.map(\.name), [unrelated[0].name])
        SessionCookieStore.restore()
        XCTAssertEqual(Set((HTTPCookieStorage.shared.cookies ?? []).map(\.name)), Set(unrelated.map(\.name)))
    }

    func testScopedClearRejectsReadAndDecodeFailuresWithoutMutation() throws {
        let original = try cookie()
        HTTPCookieStorage.shared.setCookie(original)
        let invalidArchives: [Data] = [
            Data([0, 1, 2]),
            try NSKeyedArchiver.archivedData(withRootObject: ["not a cookie"], requiringSecureCoding: false)
        ]
        for status in [errSecInteractionNotAllowed, errSecAuthFailed, errSecDecode] {
            XCTAssertThrowsError(try SessionCookieStore.clearForUrl(
                "https://moo2540.invalid", key: storageKey, storage: .shared,
                copyMatching: { _, _ in status },
                update: { _, _ in XCTFail("Must not update on read failure"); return errSecSuccess },
                remove: { _ in XCTFail("Must not delete on read failure"); return errSecSuccess }
            )) { XCTAssertEqual(($0 as NSError).code, Int(status)) }
        }
        for data in invalidArchives {
            XCTAssertThrowsError(try SessionCookieStore.clearForUrl(
                "https://moo2540.invalid", key: storageKey, storage: .shared,
                copyMatching: { _, output in output?.pointee = data as CFData; return errSecSuccess },
                update: { _, _ in XCTFail("Must not update invalid archive"); return errSecSuccess },
                remove: { _ in XCTFail("Must not delete invalid archive"); return errSecSuccess }
            ))
        }
        XCTAssertEqual((HTTPCookieStorage.shared.cookies ?? []).map(\.name), [original.name])
    }

    func testScopedClearRejectsUpdateAndDeleteFailuresWithoutClearingMemory() throws {
        let original = try cookie()
        let unrelated = try scopedCookie("other", domain: "other.invalid")
        HTTPCookieStorage.shared.setCookie(original)
        for cookies in [[original], [original, unrelated]] {
            let data = try NSKeyedArchiver.archivedData(withRootObject: cookies, requiringSecureCoding: false)
            XCTAssertThrowsError(try SessionCookieStore.clearForUrl(
                "https://moo2540.invalid", key: storageKey, storage: .shared,
                copyMatching: { _, output in output?.pointee = data as CFData; return errSecSuccess },
                update: { _, _ in errSecInteractionNotAllowed },
                remove: { _ in errSecInteractionNotAllowed }
            )) { XCTAssertEqual(($0 as NSError).code, Int(errSecInteractionNotAllowed)) }
        }
        XCTAssertEqual((HTTPCookieStorage.shared.cookies ?? []).map(\.name), [original.name])
    }

    func testScopedClearRejectsInvalidUrlsBeforeReadingArchive() throws {
        for url in ["", "/relative", "https://", "file:///moo2540.invalid"] {
            XCTAssertThrowsError(try SessionCookieStore.clearForUrl(
                url, key: storageKey, storage: .shared,
                copyMatching: { _, _ in XCTFail("Invalid URL must not read Keychain"); return errSecItemNotFound }
            ))
        }
    }

    func testScopedClearPromiseRejectsInvalidArchiveAndPreservesIt() throws {
        let data = Data([0, 1, 2])
        XCTAssertEqual(SecItemAdd([
            kSecClass: kSecClassGenericPassword, kSecAttrAccount: storageKey,
            kSecValueData: data, kSecAttrAccessible: KeychainHelper.accessibility
        ] as CFDictionary, nil), errSecSuccess)
        let rejected = expectation(description: "Promise rejected")
        NativeCookieModule().clearForUrl("https://moo2540.invalid", promise: Promise(
            resolve: { _ in XCTFail("Invalid archive must reject") },
            reject: { code, _, _ in
                XCTAssertEqual(code, "E_COOKIE_CLEAR")
                rejected.fulfill()
            }
        ))
        wait(for: [rejected], timeout: 5)
        var stored: CFTypeRef?
        XCTAssertEqual(SecItemCopyMatching([
            kSecClass: kSecClassGenericPassword, kSecAttrAccount: storageKey, kSecReturnData: true
        ] as CFDictionary, &stored), errSecSuccess)
        XCTAssertEqual(stored as? Data, data)
    }
}
