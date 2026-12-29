
import Foundation
import LocalAuthentication

@objcMembers public class EncryptedStorage: NSObject {
    
    public static let isEncrypted = true
    
    public func setItem(key: String, value: String, promise: Promise) {
        guard let dataFromValue = value.data(using: .utf8) else {
            promise.reject("An error occurred while saving value", errorCode: 0)
            return
        }
        
        let storeQuery = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrAccount: key,
            kSecValueData: dataFromValue
        ] as CFDictionary
        
        SecItemDelete(storeQuery)
        
        let status = SecItemAdd(storeQuery, nil)
        
        if status == noErr {
            promise.resolve(value)
        } else {
            promise.reject("An error occurred while saving value", errorCode: Int(status))
        }
    }
    
    public func getItem(key: String, promise: Promise) {
        let query = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrAccount: key,
            kSecReturnData: kCFBooleanTrue as Any,
            kSecMatchLimit: kSecMatchLimitOne,
            kSecUseAuthenticationContext: EncryptedStorage.nonInteractiveContext()
        ] as CFDictionary
        var dataRef: CFTypeRef?
        let status = SecItemCopyMatching(query, &dataRef)
        if status == errSecInteractionNotAllowed {
            // Device locked or item requires auth — don't delete, resolve as absent
            promise.resolve(NSNull())
        } else if status == errSecSuccess {
            guard let data = dataRef as? Data, let value = String(data: data, encoding: .utf8) else {
                promise.reject("An error occurred while retrieving value", errorCode: Int(status))
                return
            }
            promise.resolve(value)
        } else if status == errSecItemNotFound {
            promise.resolve(NSNull())
        } else {
            promise.reject("An error occurred while retrieving value", errorCode: Int(status))
        }
    }
    
    // Fails with errSecInteractionNotAllowed instead of showing an authentication prompt.
    private static func nonInteractiveContext() -> LAContext {
        let context = LAContext()
        context.interactionNotAllowed = true
        return context
    }

    public func removeItem(key: String, promise: Promise) {
        
        let query = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrAccount: key,
            kSecReturnData: kCFBooleanTrue as Any
        ] as CFDictionary
        
        let status = SecItemDelete(query)
        
        if status == noErr || status == errSecItemNotFound {
            promise.resolve(key)
        } else {
            promise.reject("An error occurred while removing value", errorCode: Int(status))
        }
    }
    
    public func clear(promise: Promise) {
        let secureItems: [CFString] = [
            kSecClassGenericPassword,
            kSecClassInternetPassword,
            kSecClassCertificate,
            kSecClassKey,
            kSecClassIdentity
        ]
        
        for item in secureItems {
            SecItemDelete([kSecClass: item] as CFDictionary)
        }
        promise.resolve(nil)
    }
}
