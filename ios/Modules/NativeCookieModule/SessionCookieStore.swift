import Foundation
import LocalAuthentication
import Security

public class SessionCookieStore {

    // MARK: - Private properties
    private static let bundleIdentifier = Bundle.main.bundleIdentifier ?? "com.mendix.app"
    private static let storageKey = bundleIdentifier + "sessionCookies"
    private static let queue = DispatchQueue(label: bundleIdentifier + ".session-cookie-store", qos: .utility)

    // MARK: - Public API
    public static func restore() {
        restore(
            storage: HTTPCookieStorage.shared,
            read: { get(key: storageKey) },
            remove: { clear() }
        )
    }

    static func restore(
        storage: HTTPCookieStorage,
        read: () -> (cookies: [HTTPCookie], migrated: Bool)?,
        remove: () -> Void
    ) {
        guard let restored = read() else {
            NSLog("SessionCookieStore: No cookies to restore")
            return
        }

        let existing = Set(storage.cookies ?? [])
        restored.cookies.filter { !existing.contains($0) }.forEach { storage.setCookie($0) }

        if restored.migrated {
            remove()
        }
    }

    public static func persist() {
        persist(completion: {})
    }

    static func persist(completion: @escaping () -> Void) {
        queue.async {
            defer { completion() }
            let sessionCookies = HTTPCookieStorage.shared.cookies?.filter { isSessionCookie($0) } ?? []
            guard !sessionCookies.isEmpty else {
                clear()
                NSLog("SessionCookieStore: Clear existing session cookies from storage")
                return
            }
            set(key: storageKey, cookies: sessionCookies)
        }
    }

    public static func clear() {
        clear(key: storageKey)
    }

    static func clearForUrl(_ url: String, completion: @escaping (Result<Void, Error>) -> Void) {
        queue.async {
            completion(Result {
                try clearForUrl(url, key: storageKey, storage: .shared)
            })
        }
    }

    // Update the durable copy first: a failed Keychain operation must not look like a cleared session.
    static func clearForUrl(
        _ url: String,
        key: String,
        storage: HTTPCookieStorage,
        copyMatching: (CFDictionary, UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus = SecItemCopyMatching,
        update: (CFDictionary, CFDictionary) -> OSStatus = SecItemUpdate,
        remove: (CFDictionary) -> OSStatus = SecItemDelete
    ) throws {
        guard let parsed = URL(string: url),
              let scheme = parsed.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = parsed.host?.lowercased(), !host.isEmpty,
              let components = URLComponents(url: parsed, resolvingAgainstBaseURL: false) else {
            throw cookieError("Expected an absolute HTTP(S) URL", code: -1)
        }
        let requestPath = components.percentEncodedPath.isEmpty ? "/" : components.percentEncodedPath
        func matches(_ cookie: HTTPCookie) -> Bool {
            let domain = cookie.domain.lowercased()
            let normalized = domain.hasPrefix(".") ? String(domain.dropFirst()) : domain
            let domainMatches = host == normalized || (domain.hasPrefix(".") && host.hasSuffix("." + normalized))
            let path = cookie.path
            // RFC 6265 path-match: prefixes must end at a slash boundary, without decoding %2F.
            let pathMatches = requestPath == path || (
                requestPath.hasPrefix(path) && (
                    path.hasSuffix("/") || requestPath.dropFirst(path.count).hasPrefix("/")
                )
            )
            return domainMatches && pathMatches
        }

        let query = [kSecClass: kSecClassGenericPassword, kSecAttrAccount: key] as CFDictionary
        let readQuery = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrAccount: key,
            kSecReturnData: true,
            kSecUseAuthenticationContext: nonInteractiveContext()
        ] as CFDictionary
        var item: CFTypeRef?
        let readStatus = copyMatching(readQuery, &item)
        if readStatus == errSecSuccess {
            guard let data = item as? Data else {
                throw cookieError("Invalid session cookie archive data", code: -2)
            }
            let decoded = ObjCExceptionCatcher.catchException {
                do {
                    let unarchiver = try NSKeyedUnarchiver(forReadingFrom: data)
                    // HTTPCookie implements NSCoding, not NSSecureCoding.
                    unarchiver.requiresSecureCoding = false
                    unarchiver.decodingFailurePolicy = .setErrorAndReturn
                    let cookies = unarchiver.decodeObject(
                        of: [NSArray.self, HTTPCookie.self],
                        forKey: NSKeyedArchiveRootObjectKey
                    )
                    unarchiver.finishDecoding()
                    return unarchiver.error == nil ? cookies : nil
                } catch {
                    return nil
                }
            }
            guard let cookies = decoded as? [HTTPCookie] else {
                throw cookieError("Invalid session cookie archive", code: -2)
            }
            let remaining = cookies.filter { !matches($0) }
            if remaining.count != cookies.count {
                if remaining.isEmpty {
                    let status = remove(query)
                    guard status == errSecSuccess || status == errSecItemNotFound else {
                        throw cookieError("Failed to delete session cookie archive", code: Int(status))
                    }
                } else {
                    let data = try NSKeyedArchiver.archivedData(withRootObject: remaining, requiringSecureCoding: false)
                    let attributes = [
                        kSecValueData: data,
                        kSecAttrAccessible: KeychainHelper.accessibility
                    ] as CFDictionary
                    let status = update(query, attributes)
                    guard status == errSecSuccess else {
                        throw cookieError("Failed to update session cookie archive", code: Int(status))
                    }
                }
            }
        } else if readStatus != errSecItemNotFound {
            throw cookieError("Failed to read session cookie archive", code: Int(readStatus))
        }

        for cookie in storage.cookies ?? [] where matches(cookie) {
            storage.deleteCookie(cookie)
        }
    }

    private static func cookieError(_ message: String, code: Int) -> NSError {
        NSError(domain: "SessionCookieStore", code: code, userInfo: [NSLocalizedDescriptionKey: message])
    }

    // MARK: - Private API
    private static func isSessionCookie(_ cookie: HTTPCookie) -> Bool {
        return cookie.expiresDate == nil
    }

    private static func set(key: String, cookies: [HTTPCookie]) {
        do {
            let data = try NSKeyedArchiver.archivedData(withRootObject: cookies, requiringSecureCoding: false)
            clear(key: key)
            let storeQuery = [
                kSecClass: kSecClassGenericPassword,
                kSecAttrAccount: key,
                kSecValueData: data,
                kSecAttrAccessible: KeychainHelper.accessibility
            ] as CFDictionary
            let status = SecItemAdd(storeQuery, nil)
            if status != noErr {
                NSLog("SessionCookieStore: Failed to persist session cookies with status: \(status)")
            }
        } catch {
            NSLog("SessionCookieStore: Failed to persist session cookies: \(error.localizedDescription)")
        }
    }

    // Fails with errSecInteractionNotAllowed instead of showing an authentication prompt.
    private static func nonInteractiveContext() -> LAContext {
        let context = LAContext()
        context.interactionNotAllowed = true
        return context
    }

    static func get(
        key: String,
        copyMatching: (CFDictionary, UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus = SecItemCopyMatching,
        migrate: (String) -> Bool = { KeychainHelper.migrateAccessibility(key: $0) },
        remove: (String) -> Void = { clear(key: $0) }
    ) -> (cookies: [HTTPCookie], migrated: Bool)? {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrAccount: key,
            kSecReturnData: true,
            kSecUseAuthenticationContext: nonInteractiveContext()
        ]
        var item: CFTypeRef?
        let status = copyMatching(query as CFDictionary, &item)

        if status == errSecInteractionNotAllowed {
            NSLog("SessionCookieStore: Item inaccessible (device locked), skipping restore")
            return nil
        } else if status == errSecSuccess, let data = item as? Data {
            let result = ObjCExceptionCatcher.catchException {
                do {
                    let unarchiver = try NSKeyedUnarchiver(forReadingFrom: data)
                    // HTTPCookie uses NSCoding, matching the existing non-secure archive format.
                    unarchiver.requiresSecureCoding = false
                    defer { unarchiver.finishDecoding() }
                    return unarchiver.decodeObject(
                        of: [NSArray.self, HTTPCookie.self],
                        forKey: NSKeyedArchiveRootObjectKey
                    )
                } catch {
                    NSLog("SessionCookieStore: Cookie decoding failed with code: \((error as NSError).code)")
                    return nil
                }
            }

            guard let cookies = result as? [HTTPCookie] else {
                NSLog("SessionCookieStore: Failed to deserialize cookies, clearing")
                remove(key)
                return nil
            }
            return (cookies, migrate(key))
        } else if status != errSecItemNotFound {
            // Any other unreadable state — delete to prevent repeated failures
            NSLog("SessionCookieStore: Unreadable legacy item (status: \(status)), clearing")
            remove(key)
            return nil
        } else {
            NSLog("SessionCookieStore: No session cookies found")
            return nil
        }
    }

    private static func clear(key: String) {
        let query = [kSecClass: kSecClassGenericPassword, kSecAttrAccount: key] as CFDictionary
        let status = SecItemDelete(query)
        if status != errSecSuccess && status != errSecItemNotFound {
            NSLog("SessionCookieStore: Failed to clear cookies with status: \(status)")
        }
    }
}
