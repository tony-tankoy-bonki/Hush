import Foundation

/// The shared space between Hush and its widget. Holds only the on-device
/// "This week in Hush" numbers. Nothing in it ever leaves the iPhone.
enum AppGroup {
    /// The App Store identifier, also listed in Hush.entitlements and HushWidget.entitlements.
    static let defaultID = "group.com.tankoybonki.hush"

    /// Sideloading tools (AltStore, SideStore) rename app groups to fit the signer's
    /// team, so the real name is read from the signing profile when there is one.
    /// App Store builds have no profile in the bundle and use `defaultID`.
    static let id: String = provisionedGroup(in: Bundle.main) ?? defaultID

    /// Shared defaults, or nil when this build has no app group (e.g. an unsigned
    /// simulator build). Callers then keep working with their own storage only.
    static let defaults: UserDefaults? = {
        guard FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id) != nil else { return nil }
        return UserDefaults(suiteName: id)
    }()

    /// Reads the first app group from embedded.mobileprovision, if any.
    static func provisionedGroup(in bundle: Bundle) -> String? {
        guard let url = bundle.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url) else { return nil }
        return group(fromProvision: data)
    }

    /// The profile is a signed wrapper around a plain XML plist; pull the plist out.
    static func group(fromProvision data: Data) -> String? {
        guard let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex) else { return nil }
        let xml = data.subdata(in: start.lowerBound..<end.upperBound)
        guard let plist = try? PropertyListSerialization.propertyList(from: xml, format: nil) as? [String: Any],
              let ents = plist["Entitlements"] as? [String: Any],
              let groups = ents["com.apple.security.application-groups"] as? [String] else { return nil }
        return groups.first { !$0.contains("*") }
    }
}
