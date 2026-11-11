import Foundation

@objcMembers
public class NativeCookieModule: NSObject {
    public func clearForUrl(_ url: String, promise: Promise) {
        SessionCookieStore.clearForUrl(url) { result in
            switch result {
            case .success:
                promise.resolve(nil)
            case .failure(let error):
                promise.reject("E_COOKIE_CLEAR", error.localizedDescription, error)
            }
        }
    }

    public func clearAll(_ promise: Promise) {
        NativeCookieModule.clearAll()
        promise.resolve(nil)
    }

    static func clearAll() {
        let storage = HTTPCookieStorage.shared
        for cookie in (storage.cookies ?? []) {
            storage.deleteCookie(cookie)
        }
        SessionCookieStore.clear()
    }
}
