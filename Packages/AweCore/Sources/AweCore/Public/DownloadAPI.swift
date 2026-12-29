// SPDX-License-Identifier: GPL-3.0-only
import Foundation
import Security

public enum DownloadAPIHTTPMethod: String, CaseIterable, Codable, Hashable, Sendable {
    case get = "GET"
    case post = "POST"
}

public enum DownloadAPIAuthentication: String, CaseIterable, Codable, Hashable, Sendable {
    case none
    case apiKey
    case bearer
}

public enum DownloadAPIMediaType: String, CaseIterable, Codable, Hashable, Sendable {
    case video
    case gallery
}

public struct DownloadAPIProfile: Codable, Identifiable, Sendable, Equatable {
    public var id: UUID
    public var name: String
    public var endpoint: String
    public var method: DownloadAPIHTTPMethod
    public var responsePath: String
    public var authentication: DownloadAPIAuthentication
    public var apiKeyHeader: String

    public init(
        id: UUID = UUID(),
        name: String = "",
        endpoint: String = "",
        method: DownloadAPIHTTPMethod = .post,
        responsePath: String = "",
        authentication: DownloadAPIAuthentication = .none,
        apiKeyHeader: String = "X-API-Key"
    ) {
        self.id = id
        self.name = name
        self.endpoint = endpoint
        self.method = method
        self.responsePath = responsePath
        self.authentication = authentication
        self.apiKeyHeader = apiKeyHeader
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case method
        case responsePath
        case authentication
        case apiKeyHeader
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        endpoint = ""
        method = try values.decode(DownloadAPIHTTPMethod.self, forKey: .method)
        responsePath = try values.decode(String.self, forKey: .responsePath)
        authentication = try values.decode(DownloadAPIAuthentication.self, forKey: .authentication)
        apiKeyHeader = try values.decode(String.self, forKey: .apiKeyHeader)
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id)
        try values.encode(name, forKey: .name)
        try values.encode(method, forKey: .method)
        try values.encode(responsePath, forKey: .responsePath)
        try values.encode(authentication, forKey: .authentication)
        try values.encode(apiKeyHeader, forKey: .apiKeyHeader)
    }
}

public struct DownloadAPIProfileSettings: Identifiable, Sendable, Equatable {
    public var profile: DownloadAPIProfile
    public var parametersJSON: String
    public var headersJSON: String
    public var credential: String

    public var id: UUID { profile.id }

    public init(
        profile: DownloadAPIProfile,
        parametersJSON: String = #"{"url":"{{url}}","aweme_id":"{{aweme_id}}","type":"{{type}}"}"#,
        headersJSON: String = "{}",
        credential: String = ""
    ) {
        self.profile = profile
        self.parametersJSON = parametersJSON
        self.headersJSON = headersJSON
        self.credential = credential
    }
}

public enum DownloadAPIProfileStore {
    private static let profilesKey = "download.api.profiles.v2"
    private static let selectedProfileKey = "download.api.selected.v2"
    private static let migrationKey = "download.api.migrated.v2"
    private static let legacyID = UUID(uuidString: "7F3E0B64-12DF-4C5C-A328-3EEBA94D1A50")!

    public static func profiles() throws -> [DownloadAPIProfile] {
        try migrateLegacyConfiguration()
        return try readProfiles()
    }

    public static func defaultProfileID() throws -> UUID? {
        try migrateLegacyConfiguration()
        guard let raw = UserDefaults.standard.string(forKey: selectedProfileKey) else { return nil }
        guard let id = UUID(uuidString: raw) else {
            throw AweError.failed("默认下载接口配置无效")
        }
        return id
    }

    public static func settings(for id: UUID) throws -> DownloadAPIProfileSettings {
        guard var profile = try profiles().first(where: { $0.id == id }) else {
            throw AweError.failed("找不到该自定义下载接口")
        }
        let secrets = try DownloadAPIKeychain.read(id: id)
        profile.endpoint = secrets?.endpoint ?? ""
        return DownloadAPIProfileSettings(
            profile: profile,
            parametersJSON: secrets?.parametersJSON ?? #"{"url":"{{url}}","aweme_id":"{{aweme_id}}","type":"{{type}}"}"#,
            headersJSON: secrets?.headersJSON ?? "{}",
            credential: secrets?.credential ?? ""
        )
    }

    public static func current() throws -> DownloadAPIProfileSettings? {
        guard let id = try defaultProfileID() else { return nil }
        return try settings(for: id)
    }

    public static func save(_ settings: DownloadAPIProfileSettings) throws {
        try validate(settings)
        var storedProfiles = try profiles()
        if let index = storedProfiles.firstIndex(where: { $0.id == settings.profile.id }) {
            storedProfiles[index] = settings.profile
        } else {
            storedProfiles.append(settings.profile)
        }
        try DownloadAPIKeychain.write(
            id: settings.profile.id,
            secrets: DownloadAPISecrets(
                endpoint: settings.profile.endpoint,
                parametersJSON: settings.parametersJSON,
                headersJSON: settings.headersJSON,
                credential: settings.credential
            )
        )
        try writeProfiles(storedProfiles)
    }

    public static func setDefault(_ id: UUID?) throws {
        if let id, !(try profiles()).contains(where: { $0.id == id }) {
            throw AweError.failed("找不到要设为默认的下载接口")
        }
        if let id {
            UserDefaults.standard.set(id.uuidString, forKey: selectedProfileKey)
        } else {
            UserDefaults.standard.removeObject(forKey: selectedProfileKey)
        }
    }

    public static func delete(_ id: UUID) throws {
        var storedProfiles = try profiles()
        guard storedProfiles.contains(where: { $0.id == id }) else { return }
        try DownloadAPIKeychain.delete(id: id)
        storedProfiles.removeAll { $0.id == id }
        try writeProfiles(storedProfiles)
        if UserDefaults.standard.string(forKey: selectedProfileKey) == id.uuidString {
            UserDefaults.standard.removeObject(forKey: selectedProfileKey)
        }
    }

    public static func validate(_ settings: DownloadAPIProfileSettings) throws {
        guard !settings.profile.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw AweError.failed("请填写接口名称")
        }
        _ = try DownloadAPIService.makeRequest(settings: settings, values: DownloadAPIService.testValues)
    }

    public static func testConnection(_ settings: DownloadAPIProfileSettings) async throws {
        let request = try DownloadAPIService.makeRequest(settings: settings, values: DownloadAPIService.testValues)
        let session = DownloadAPIService.cookieFreeSession()
        defer { session.invalidateAndCancel() }
        let (_, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw AweError.failed("接口返回了非成功状态")
        }
    }

    private static func writeProfiles(_ profiles: [DownloadAPIProfile]) throws {
        do {
            UserDefaults.standard.set(try JSONEncoder().encode(profiles), forKey: profilesKey)
        } catch {
            throw AweError.failed("无法保存自定义下载接口配置")
        }
    }

    private static func migrateLegacyConfiguration() throws {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: migrationKey) else { return }

        let endpoint = defaults.string(forKey: "download.api.endpoint")?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let credential = defaults.string(forKey: "download.api.key") ?? ""
        let enabled = defaults.bool(forKey: "download.api.enabled")

        if !endpoint.isEmpty || !credential.isEmpty {
            var storedProfiles = try readProfiles()
            let id = legacyID
            if !storedProfiles.contains(where: { $0.id == id }) {
                storedProfiles.append(
                    DownloadAPIProfile(
                        id: id,
                        name: "原有自定义接口",
                        endpoint: endpoint,
                        method: .post,
                        authentication: credential.isEmpty ? .none : .bearer
                    )
                )
                try writeProfiles(storedProfiles)
            }
            if try DownloadAPIKeychain.read(id: id) == nil {
                try DownloadAPIKeychain.write(
                    id: id,
                    secrets: DownloadAPISecrets(
                        endpoint: endpoint,
                        parametersJSON: #"{"url":"{{url}}","aweme_id":"{{aweme_id}}","type":"{{type}}"}"#,
                        headersJSON: "{}",
                        credential: credential
                    )
                )
            }
            if enabled, defaults.string(forKey: selectedProfileKey) == nil {
                defaults.set(id.uuidString, forKey: selectedProfileKey)
            }
        }

        defaults.removeObject(forKey: "download.api.endpoint")
        defaults.removeObject(forKey: "download.api.key")
        defaults.removeObject(forKey: "download.api.enabled")
        defaults.set(true, forKey: migrationKey)
    }

    private static func readProfiles() throws -> [DownloadAPIProfile] {
        guard let data = UserDefaults.standard.data(forKey: profilesKey) else { return [] }
        do {
            return try JSONDecoder().decode([DownloadAPIProfile].self, from: data)
        } catch {
            throw AweError.failed("无法读取自定义下载接口配置")
        }
    }
}

private struct DownloadAPISecrets: Codable {
    var endpoint: String
    var parametersJSON: String
    var headersJSON: String
    var credential: String
}

private enum DownloadAPIKeychain {
    private static let service = "awe.download.api.profile"

    static func read(id: UUID) throws -> DownloadAPISecrets? {
        let query = baseQuery(id: id).merging([
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]) { $1 }
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else {
            throw AweError.failed("无法读取下载接口的钥匙串配置（\(status)）")
        }
        do {
            return try JSONDecoder().decode(DownloadAPISecrets.self, from: data)
        } catch {
            throw AweError.failed("下载接口的钥匙串配置无效")
        }
    }

    static func write(id: UUID, secrets: DownloadAPISecrets) throws {
        let data: Data
        do {
            data = try JSONEncoder().encode(secrets)
        } catch {
            throw AweError.failed("无法编码下载接口的安全配置")
        }
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        var status = SecItemUpdate(baseQuery(id: id) as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(baseQuery(id: id).merging(attributes) { $1 } as CFDictionary, nil)
        }
        guard status == errSecSuccess else {
            throw AweError.failed("无法安全保存下载接口凭据（\(status)）")
        }
    }

    static func delete(id: UUID) throws {
        let status = SecItemDelete(baseQuery(id: id) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw AweError.failed("无法删除下载接口凭据（\(status)）")
        }
    }

    private static func baseQuery(id: UUID) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: id.uuidString
        ]
    }
}

public enum DownloadAPIService {
    static let testValues = ["url": "https://example.invalid/", "aweme_id": "test", "type": "video"]

    public static func testResolve(
        shareLink: String,
        mediaType: DownloadAPIMediaType = .video,
        settings: DownloadAPIProfileSettings
    ) async throws -> [URL] {
        let link = shareLink.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parsed = URL(string: link),
              let scheme = parsed.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              parsed.host != nil else {
            throw AweError.failed("请输入有效的作品分享链接")
        }
        let values = [
            "url": link,
            "aweme_id": "",
            "type": mediaType.rawValue
        ]
        let request = try makeRequest(settings: settings, values: values)
        let session = cookieFreeSession()
        defer { session.invalidateAndCancel() }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw AweError.failed("解析接口没有返回 HTTP 响应")
        }
        guard (200...299).contains(http.statusCode) else {
            throw AweError.failed("解析接口返回 HTTP \(http.statusCode)")
        }
        let object = try responseObject(data)
        let path = settings.profile.responsePath.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidates = path.isEmpty
            ? extractCommonMedia(from: object, preferredGallery: mediaType == .gallery)
            : value(at: path, in: object)
        let urls = candidates.flatMap { mediaURLs(in: $0) }
        guard !urls.isEmpty else {
            throw AweError.failed("接口未解析出可下载的媒体地址，请检查 JSON 字段路径")
        }
        return urls
    }

    static func resolve(post: Post, settings: DownloadAPIProfileSettings) async throws -> [URL] {
        let values = [
            "url": post.webURL.absoluteString,
            "aweme_id": post.id,
            "type": post.isGallery ? "gallery" : "video"
        ]
        let request = try makeRequest(settings: settings, values: values)
        let session = cookieFreeSession()
        defer { session.invalidateAndCancel() }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw AweError.failed("自定义解析接口没有返回 HTTP 响应")
        }
        guard (200...299).contains(http.statusCode) else {
            throw AweError.failed("自定义解析接口返回 HTTP \(http.statusCode)")
        }

        let object = try responseObject(data)
        let path = settings.profile.responsePath.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidates = path.isEmpty
            ? extractCommonMedia(from: object, preferredGallery: post.isGallery)
            : value(at: path, in: object)
        let urls = candidates.flatMap { mediaURLs(in: $0) }
        guard !urls.isEmpty else {
            throw AweError.failed("自定义 API 未返回可下载的媒体地址，请检查 JSON 字段路径")
        }
        return urls
    }

    static func makeRequest(settings: DownloadAPIProfileSettings, values: [String: String]) throws -> URLRequest {
        guard let endpoint = URL(string: settings.profile.endpoint),
              let scheme = endpoint.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              endpoint.host != nil,
              endpoint.user == nil,
              endpoint.password == nil else {
            throw AweError.failed("请填写有效的 HTTP 或 HTTPS API 地址，不要将凭据放入 URL")
        }

        let parameters = try jsonObject(settings.parametersJSON, label: "请求参数")
        let headerValues = try jsonObject(settings.headersJSON, label: "请求 Headers")
        var request = URLRequest(url: endpoint)
        request.httpMethod = settings.profile.method.rawValue
        request.timeoutInterval = 30
        request.httpShouldHandleCookies = false
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        for (name, rawValue) in headerValues {
            guard let value = rawValue as? String,
                  !name.isEmpty, !name.contains("\r"), !name.contains("\n"),
                  !value.contains("\r"), !value.contains("\n") else {
                throw AweError.failed("请求 Headers 必须是名称和值均为字符串的 JSON 对象")
            }
            guard name.caseInsensitiveCompare("Cookie") != .orderedSame else {
                throw AweError.failed("自定义 API 不允许设置 Cookie Header")
            }
            request.setValue(replacingPlaceholders(in: value, values: values), forHTTPHeaderField: name)
        }

        let resolvedParameters = replacingPlaceholders(in: parameters, values: values)
        switch settings.profile.method {
        case .get:
            guard var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false) else {
                throw AweError.failed("无法解析 API 地址")
            }
            var items = components.queryItems ?? []
            items += resolvedParameters.map { key, value in
                URLQueryItem(name: key, value: queryValue(value))
            }
            components.queryItems = items
            guard let url = components.url else { throw AweError.failed("无法生成 GET 请求地址") }
            request.url = url
        case .post:
            if request.value(forHTTPHeaderField: "Content-Type") == nil {
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            }
            request.httpBody = try JSONSerialization.data(withJSONObject: resolvedParameters)
        }

        let credential = settings.credential.trimmingCharacters(in: .whitespacesAndNewlines)
        switch settings.profile.authentication {
        case .none:
            break
        case .apiKey:
            let header = settings.profile.apiKeyHeader.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !header.isEmpty, !header.contains("\r"), !header.contains("\n") else {
                throw AweError.failed("请填写有效的 API Key Header 名称")
            }
            guard header.caseInsensitiveCompare("Cookie") != .orderedSame else {
                throw AweError.failed("API Key 不能使用 Cookie Header")
            }
            if !credential.isEmpty { request.setValue(credential, forHTTPHeaderField: header) }
        case .bearer:
            if !credential.isEmpty {
                let token = credential.hasPrefix("Bearer ") ? String(credential.dropFirst(7)) : credential
                request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            }
        }
        return request
    }

    static func download(
        request: URLRequest,
        allowsCookies: Bool,
        fileProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> URL {
        let delegate = DownloadProgressDelegate(progress: fileProgress)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                delegate.start(request: request, allowsCookies: allowsCookies, continuation: continuation)
            }
        } onCancel: {
            delegate.cancel()
        }
    }

    static func verify(_ url: URL) async throws -> Bool {
        guard FileManager.default.fileExists(atPath: url.path),
              let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
              (values.fileSize ?? 0) > 0 else { return false }
        return true
    }

    static func cookieFreeSession() -> URLSession {
        URLSession(configuration: cookieFreeConfiguration())
    }

    static func jsonObject(_ json: String, label: String) throws -> [String: Any] {
        guard let data = json.data(using: .utf8),
              let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AweError.failed("\(label)必须是有效的 JSON 对象")
        }
        return object
    }

    private static func responseObject(_ data: Data) throws -> Any {
        do {
            return try JSONSerialization.jsonObject(with: data)
        } catch {
            throw AweError.failed("解析接口返回的内容不是有效 JSON：\(error.localizedDescription)")
        }
    }

    static func value(at path: String, in object: Any) -> [Any] {
        let normalized = path.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "$.", with: "")
            .replacingOccurrences(of: "$", with: "")
            .replacingOccurrences(of: "[", with: ".")
            .replacingOccurrences(of: "]", with: "")
        let components = normalized.split(separator: ".").map(String.init)
        guard !components.isEmpty else { return [object] }
        return components.reduce([object]) { current, component in
            current.flatMap { value in
                if component == "*" { return value as? [Any] ?? [] }
                if let index = Int(component), let array = value as? [Any], array.indices.contains(index) {
                    return [array[index]]
                }
                if let dictionary = value as? [String: Any], let next = dictionary[component] {
                    return [next]
                }
                return []
            }
        }
    }

    static func extractCommonMedia(from object: Any, preferredGallery: Bool) -> [Any] {
        if let string = object as? String, isHTTPURL(string) { return [string] }
        if let array = object as? [Any] {
            return array.flatMap { extractCommonMedia(from: $0, preferredGallery: preferredGallery) }
        }
        guard let dictionary = object as? [String: Any] else { return [] }
        let keys = preferredGallery
            ? ["images", "image_urls", "image_url", "gallery", "pics", "covers"]
            : ["video_url", "video", "download_url", "downloadUrl", "play_url", "play", "url", "file"]
        for key in keys {
            if let value = dictionary[key] {
                let result = mediaValues(in: value)
                if !result.isEmpty { return result }
            }
        }
        for key in ["data", "result", "response", "body"] {
            if let value = dictionary[key] {
                let result = extractCommonMedia(from: value, preferredGallery: preferredGallery)
                if !result.isEmpty { return result }
            }
        }
        return []
    }

    private static func mediaValues(in value: Any) -> [Any] {
        if let string = value as? String, isHTTPURL(string) { return [string] }
        if let array = value as? [Any] { return array.flatMap(mediaValues(in:)) }
        if let dictionary = value as? [String: Any] {
            return extractCommonMedia(from: dictionary, preferredGallery: true)
                + extractCommonMedia(from: dictionary, preferredGallery: false)
        }
        return []
    }

    private static func mediaURLs(in value: Any) -> [URL] {
        if let string = value as? String, isHTTPURL(string), let url = URL(string: string) { return [url] }
        if let array = value as? [Any] { return array.flatMap(mediaURLs(in:)) }
        if let dictionary = value as? [String: Any] {
            return mediaURLs(in: extractCommonMedia(from: dictionary, preferredGallery: true))
                + mediaURLs(in: extractCommonMedia(from: dictionary, preferredGallery: false))
        }
        return []
    }

    private static func replacingPlaceholders(in value: String, values: [String: String]) -> String {
        values.reduce(value) { result, pair in
            result.replacingOccurrences(of: "{{\(pair.key)}}", with: pair.value)
        }
    }

    private static func replacingPlaceholders(in value: [String: Any], values: [String: String]) -> [String: Any] {
        value.mapValues { replacingPlaceholders(in: $0, values: values) }
    }

    private static func replacingPlaceholders(in value: Any, values: [String: String]) -> Any {
        if let string = value as? String {
            return replacingPlaceholders(in: string, values: values)
        }
        if let array = value as? [Any] { return array.map { replacingPlaceholders(in: $0, values: values) } }
        if let dictionary = value as? [String: Any] { return replacingPlaceholders(in: dictionary, values: values) }
        return value
    }

    private static func isHTTPURL(_ string: String) -> Bool {
        guard let url = URL(string: string), let scheme = url.scheme?.lowercased() else { return false }
        return ["http", "https"].contains(scheme) && url.host != nil
    }

    private static func queryValue(_ value: Any) -> String? {
        if value is NSNull { return nil }
        if let string = value as? String { return string }
        guard JSONSerialization.isValidJSONObject([value]),
              let data = try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed, .sortedKeys]) else {
            return String(describing: value)
        }
        return String(data: data, encoding: .utf8)
    }

    static func cookieFreeConfiguration() -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        return configuration
    }
}

private final class DownloadProgressDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let progress: @Sendable (Double) -> Void
    private let lock = NSLock()
    private var continuation: CheckedContinuation<URL, Error>?
    private var session: URLSession?
    private var task: URLSessionDownloadTask?
    private var finished = false
    private var cancelled = false

    init(progress: @escaping @Sendable (Double) -> Void) {
        self.progress = progress
    }

    func start(
        request: URLRequest,
        allowsCookies: Bool,
        continuation: CheckedContinuation<URL, Error>
    ) {
        let configuration = allowsCookies ? URLSessionConfiguration.default : DownloadAPIService.cookieFreeConfiguration()
        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
        let task = session.downloadTask(with: request)

        lock.lock()
        self.continuation = continuation
        self.session = session
        self.task = task
        let shouldCancel = cancelled
        lock.unlock()

        task.resume()
        if shouldCancel { task.cancel() }
    }

    func cancel() {
        lock.lock()
        cancelled = true
        let task = self.task
        lock.unlock()
        task?.cancel()
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesExpectedToWrite > 0 else { return }
        progress(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        if let http = downloadTask.response as? HTTPURLResponse,
           !(200...299).contains(http.statusCode) {
            complete(.failure(AweError.failed("媒体服务器返回 HTTP \(http.statusCode)")), session: session)
            return
        }
        let destination = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(location.pathExtension)
        do {
            try FileManager.default.copyItem(at: location, to: destination)
            progress(1)
            complete(.success(destination), session: session)
        } catch {
            complete(.failure(error), session: session)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }
        complete(.failure(error), session: session)
    }

    private func complete(_ result: Result<URL, Error>, session: URLSession) {
        lock.lock()
        guard !finished else {
            lock.unlock()
            return
        }
        finished = true
        let continuation = self.continuation
        self.continuation = nil
        task = nil
        self.session = nil
        lock.unlock()

        continuation?.resume(with: result)
        session.finishTasksAndInvalidate()
    }
}
