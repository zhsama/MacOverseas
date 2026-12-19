import Darwin
import Foundation
import Security

enum QwenCredentialError: LocalizedError {
    case invalid, unavailable(OSStatus), transfer, identity

    var errorDescription: String? {
        switch self {
        case .invalid: return "请为所选服务地址重新输入 API Key。绘图使用其他服务时需单独输入。"
        case .unavailable(let status): return "系统钥匙串无法读写（\(status)），桥接已停止。请解锁后重新保存。"
        case .transfer: return "本机配置传递失败，请重新保存。"
        case .identity: return "无法切换到非特权用户，桥接已停止。"
        }
    }
}

// The only serialization that includes credentials is an in-memory message or a Keychain value.
// Replace the active profile as one item so a partial update cannot pair old keys with new routes.
struct QwenBridgeProfile: Codable, Equatable {
    private struct Credential: Codable, Equatable {
        let provider: QwenBridgeProviderID
        let endpoint: String
        let key: String
    }

    private let settings: QwenBridgeConfig
    private let chat: Credential
    private let image: Credential?

    init(_ config: QwenBridgeConfig) throws {
        guard !config.normalizedBaseURL().isEmpty, !config.effectiveModel.isEmpty else { throw QwenCredentialError.invalid }
        var clean = config
        clean.apiKey = ""
        clean.imageAPIKey = ""
        clean.baseURL = config.normalizedBaseURL()
        settings = clean
        chat = Credential(provider: config.provider, endpoint: clean.baseURL, key: config.apiKey)
        if let provider = config.imageProvider, !config.imagesUseChatDestination {
            guard let endpoint = config.imageEndpoint, !endpoint.isEmpty else { throw QwenCredentialError.invalid }
            image = Credential(provider: provider, endpoint: endpoint, key: config.imageAPIKey)
        } else {
            image = nil
        }
    }

    func resolved(previous: QwenBridgeProfile? = nil) throws -> QwenBridgeConfig {
        func key(_ entry: Credential, for provider: QwenBridgeProviderID, at url: String?, old: Credential?) throws -> String {
            guard entry.provider == provider, entry.endpoint == url else { throw QwenCredentialError.invalid }
            if QwenBridgeConfig.validKey(entry.key) { return entry.key }
            guard entry.key.isEmpty, let old, old.provider == provider, old.endpoint == url,
                  QwenBridgeConfig.validKey(old.key) else { throw QwenCredentialError.invalid }
            return old.key
        }
        var config = settings
        config.apiKey = try key(chat, for: config.provider, at: config.normalizedBaseURL(), old: previous?.chat)
        guard config.canSendChat else { throw QwenCredentialError.invalid }
        if let provider = config.imageProvider, !config.imagesUseChatDestination {
            guard let image else { throw QwenCredentialError.invalid }
            config.imageAPIKey = try key(image, for: provider, at: config.imageEndpoint, old: previous?.image)
            guard config.resolvedImageTarget() != nil, config.imageAPIKey != config.apiKey else { throw QwenCredentialError.invalid }
        }
        // Reject accidental pastes into fields that may appear in the public status or diagnostics.
        let exposed = [config.baseURL, config.model, config.imageBaseURL, config.imageModel, config.systemPrompt]
        for secret in [config.apiKey, config.imageAPIKey] where !secret.isEmpty {
            guard !exposed.contains(where: { $0.contains(secret) }) else { throw QwenCredentialError.invalid }
        }
        return config
    }

    var needsPrevious: Bool { chat.key.isEmpty || image?.key.isEmpty == true }
}

struct QwenBridgeKeychain {
    let read: () throws -> Data?
    let write: (Data) throws -> Void
    let delete: () throws -> Void

    // Only the system launchd job uses this store. Its default file-based keychain is System.
    static let system = QwenBridgeKeychain(read: {
        var query = item
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var value: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &value)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = value as? Data else { throw QwenCredentialError.unavailable(status) }
        return data
    }, write: { data in
        var values = item
        values[kSecValueData] = data
        var status = SecItemAdd(values as CFDictionary, nil)
        if status == errSecDuplicateItem {
            status = SecItemUpdate(item as CFDictionary, [kSecValueData: data] as CFDictionary)
        }
        guard status == errSecSuccess else { throw QwenCredentialError.unavailable(status) }
    }, delete: {
        let status = SecItemDelete(item as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw QwenCredentialError.unavailable(status) }
    })

    private static var item: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: QwenBridgeConstants.daemonLabel,
         kSecAttrAccount: "active-profile-v1"]
    }

    func load() throws -> QwenBridgeConfig {
        guard let data = try read() else { throw QwenCredentialError.unavailable(errSecItemNotFound) }
        return try PropertyListDecoder().decode(QwenBridgeProfile.self, from: data).resolved()
    }

    func save(_ submission: QwenBridgeProfile) throws -> QwenBridgeConfig {
        let prior = submission.needsPrevious ? try QwenBridgeProfile(load()) : nil
        let config = try submission.resolved(previous: prior)
        try write(PropertyListEncoder().encode(QwenBridgeProfile(config)))
        guard try load() == config else { throw QwenCredentialError.unavailable(errSecDecode) }
        return config
    }
}

// osascript cannot inherit an anonymous pipe into its privileged shell. Use a short-lived
// private Unix socket instead. Only a root peer can receive the submission after authorization.
enum QwenBridgeTransfer {
    static let maxBytes = 64 * 1024

    private static func socketPath(_ id: UUID) -> String { "/private/tmp/MacOverseas-\(id.uuidString)/save" }

    private static func openSocket(_ id: UUID, listening: Bool) throws -> Int32 {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = socketPath(id).utf8CString
        guard bytes.count <= MemoryLayout.size(ofValue: address.sun_path) else { throw QwenCredentialError.transfer }
        withUnsafeMutableBytes(of: &address.sun_path) { dest in
            bytes.withUnsafeBytes { dest.copyBytes(from: $0) }
        }
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw QwenCredentialError.transfer }
        let result = withUnsafePointer(to: &address) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                let size = socklen_t(MemoryLayout<sockaddr_un>.size)
                return listening ? bind(fd, $0, size) : connect(fd, $0, size)
            }
        }
        guard result == 0 else { close(fd); throw QwenCredentialError.transfer }
        return fd
    }

    private static func verify(_ fd: Int32, uid: uid_t) throws {
        var user: uid_t = 0, group: gid_t = 0
        var timeout = timeval(tv_sec: 5, tv_usec: 0)
        var one: Int32 = 1
        guard getpeereid(fd, &user, &group) == 0, user == uid,
              setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout.size(ofValue: one))) == 0,
              setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout.size(ofValue: timeout))) == 0,
              setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout.size(ofValue: timeout))) == 0
        else { throw QwenCredentialError.transfer }
    }

    static func offer<T>(_ config: QwenBridgeConfig, receiver: uid_t = 0, authorize: (UUID) throws -> T) throws -> T {
        let bytes = try PropertyListEncoder().encode(QwenBridgeProfile(config))
        guard bytes.count <= maxBytes else { throw QwenCredentialError.transfer }
        let id = UUID()
        let path = socketPath(id)
        let dir = (path as NSString).deletingLastPathComponent
        guard mkdir(dir, 0o700) == 0 else { throw QwenCredentialError.transfer }
        defer { unlink(path); rmdir(dir) }
        let fd = try openSocket(id, listening: true)
        guard listen(fd, 1) == 0, fcntl(fd, F_SETFL, O_NONBLOCK) == 0 else {
            close(fd)
            throw QwenCredentialError.transfer
        }
        let queue = DispatchQueue(label: "MacOverseas.CredentialTransfer")
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setCancelHandler { close(fd) }
        source.setEventHandler {
            let client = accept(fd, nil, nil)
            guard client >= 0 else { return }
            let file = FileHandle(fileDescriptor: client, closeOnDealloc: true)
            defer { try? file.close() }
            do {
                try verify(client, uid: receiver)
                source.cancel()
                guard fcntl(client, F_SETFL, 0) == 0 else { return }
                try file.write(contentsOf: bytes)
            } catch { return }
        }
        source.resume()
        defer { source.cancel(); queue.sync {} }
        return try authorize(id)
    }

    static func receive(id: UUID, owner: uid_t) throws -> QwenBridgeProfile {
        let fd = try openSocket(id, listening: false)
        defer { close(fd) }
        try verify(fd, uid: owner)
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        var bytes = Data()
        while let chunk = try file.read(upToCount: maxBytes + 1 - bytes.count), !chunk.isEmpty {
            bytes.append(chunk)
            guard bytes.count <= maxBytes else { throw QwenCredentialError.transfer }
        }
        return try PropertyListDecoder().decode(QwenBridgeProfile.self, from: bytes)
    }
}

enum QwenBridgePrivileges {
    static func drop() throws {
        guard let account = getpwnam("nobody") else { throw QwenCredentialError.identity }
        let uid = account.pointee.pw_uid, gid = account.pointee.pw_gid
        var group = gid
        guard uid != 0, gid != 0, uid != uid_t.max, gid != gid_t.max,
              setgroups(1, &group) == 0, setgid(gid) == 0, setuid(uid) == 0,
              getuid() == uid, geteuid() == uid, getgid() == gid, getegid() == gid,
              getgroups(1, &group) == 1, group == gid, setuid(0) != 0 else { throw QwenCredentialError.identity }
    }
}
