import Foundation

package enum EasyTierSigningMode {
    package static let infoPlistKey = "EasyTierSigningMode"
    package static let adhocValue = "adhoc"

    package static func isAdHoc(in infoDictionary: [String: Any]?) -> Bool {
        guard let rawValue = infoDictionary?[infoPlistKey] as? String else {
            return false
        }
        return rawValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == adhocValue
    }

    package static var isCurrentProcessAdHoc: Bool {
        isAdHoc(in: Bundle.main.infoDictionary)
    }
}
