import Foundation
import Security

// Diagnostic only, for our single-architecture test executable. Read the two
// declarations from its own optional XML entitlement slot. This never grants
// access: only a successful, explicitly scoped Security operation can do that.
// DER-only, unreadable or unrecognised layouts are reported as unknown.
enum SigningMetadata {
    static func read() -> [String: Any]? {
        guard let url = Bundle.main.executableURL,
              let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
        return xml(data)
    }

    static func xml(_ data: Data) -> [String: Any]? {
        func word(_ offset: Int, little: Bool = false) -> Int {
            guard offset >= 0, offset <= data.count - 4 else { return -1 }
            let raw = data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self) }
            return Int(little ? UInt32(littleEndian: raw) : UInt32(bigEndian: raw))
        }
        guard word(0, little: true) == 0xfeedfacf else { return nil }
        let commands = word(16, little: true)
        let end = 32 + word(20, little: true)
        guard commands > 0, commands <= 4096, end <= data.count else { return nil }
        var cursor = 32
        for _ in 0..<commands {
            let length = word(cursor + 4, little: true)
            guard length >= 8, cursor + length <= end else { return nil }
            defer { cursor += length }
            guard word(cursor, little: true) == 0x1d else { continue } // LC_CODE_SIGNATURE
            guard length >= 16 else { return nil }
            let start = word(cursor + 8, little: true)
            let size = word(cursor + 12, little: true)
            let total = word(start + 4)
            let slots = word(start + 8)
            guard start >= end, size >= 12, start + size <= data.count,
                  word(start) == 0xfade0cc0, total <= size, slots > 0, slots <= 128,
                  12 + 8 * slots <= total else { return nil }
            for i in 0..<slots {
                let entry = start + 12 + 8 * i
                guard word(entry) == 5 else { continue }
                let offset = word(entry + 4)
                let item = start + offset
                let bytes = word(item + 4)
                guard offset >= 12 + 8 * slots, word(item) == 0xfade7171,
                      bytes > 8, bytes <= 262144, offset + bytes <= total else { return nil }
                let plist = data.subdata(in: (item + 8)..<(item + bytes))
                let object = try? PropertyListSerialization.propertyList(from: plist, options: [], format: nil)
                return object as? [String: Any]
            }
            break
        }
        return nil
    }
}

enum SigningProbe {
    typealias KC = HolygramStandaloneKeychain
    static let identifier = "org.steaqel.HolyGram.GroupCheck"

    // Diagnostic output contains fixed labels and OSStatus only. Neither the
    // prefix nor the bundle ID, entitlements, or profile ever leave the app.
    static func kind(_ value: String?, id: String) -> String {
        guard let value, !value.isEmpty else { return "N" }
        if value.contains("*") { return "W" }
        if value.hasPrefix("group.") { return "G" }
        guard let dot = value.firstIndex(of: ".") else { return "O" }
        let tail = String(value[value.index(after: dot)...])
        if tail == id { return "E" }
        if tail == id.lowercased() { return "L" }
        if tail.lowercased() == id.lowercased() { return "C" }
        if tail.lowercased().hasPrefix(id.lowercased() + ".") { return "S" }
        return "O"
    }

    static func run(id: String, declarations: [String: Any]?, ops: KC.Operations = .system) -> String {
        guard id == identifier else { return "ID-CHANGED" }
        let app = declarations?["application-identifier"] as? String
        let groups = declarations?["keychain-access-groups"] as? [String]
        var first: String?
        var attempted = Set<String>()
        let current = KC.Operations(add: { query in
            let result = ops.add(query)
            if let group = query[kSecAttrAccessGroup as String] as? String {
                attempted.insert(group)
            } else {
                first = result.1
            }
            return result
        }, read: ops.read, remove: ops.remove)
        // Never use BuildConfig's persistent bundleSeedID account in a separate test app.
        let result = KC.resolve(bundleId: id, legacyGroup: { nil }, operations: current)
        let info = kind(first, id: id) + kind(app, id: id) + kind(groups?.first, id: id)
        guard case let .failure(failure) = result else { return "OK-" + info }
        let problem = failure.stage + (failure.status.map { String($0) } ?? "") + "-" + info
        guard failure.stage == "GROUP" ||
              (["ADD", "PRIVATE"].contains(failure.stage) && failure.status == errSecMissingEntitlement)
        else { return problem }

        // Only test the checker's own exact or lowercase bundle ID. Never read,
        // enumerate or accept any shared, wildcard or unrelated group. Reuse the
        // production UUID, marker, read-back and cleanup, with an explicit group.
        for source in [app, first, groups?.first].compactMap({ $0 }) {
            guard let dot = source.firstIndex(of: ".") else { continue }
            let prefix = String(source[...dot])
            for candidate in [prefix + id, prefix + id.lowercased()] {
                guard KC.isPrivate(candidate, bundleId: id), attempted.insert(candidate).inserted else { continue }
                let scoped = KC.Operations(add: { attributes in
                    var query = attributes
                    query[kSecAttrAccessGroup as String] = candidate
                    return ops.add(query)
                }, read: ops.read, remove: ops.remove)
                switch KC.resolve(bundleId: id, legacyGroup: { nil }, operations: scoped) {
                case let .success(group):
                    guard group == candidate else { return "MISMATCH-" + info }
                    return (candidate == prefix + id ? "EXACT-" : "LOWER-") + info
                case let .failure(error):
                    if error.stage != "ADD" || error.status != errSecMissingEntitlement {
                        return "ALT-" + error.stage + (error.status.map { String($0) } ?? "") + "-" + info
                    }
                }
            }
        }
        return problem
    }
}
