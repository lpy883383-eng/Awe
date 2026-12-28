// SPDX-License-Identifier: GPL-3.0-only
import Foundation

public struct DownloadAPIConfig: Sendable, Equatable {
    public var enabled: Bool
    public var endpoint: URL?
    public var apiKey: String?

    public init(enabled: Bool = false, endpoint: URL? = nil, apiKey: String? = nil) {
        self.enabled = enabled
        self.endpoint = endpoint
        self.apiKey = apiKey
    }

    public static var current: DownloadAPIConfig {
        let d = UserDefaults.standard
        let enabled = d.bool(forKey: "download.api.enabled")
        let endpoint = d.string(forKey: "download.api.endpoint").flatMap(URL.init(string:))
        let apiKey = d.string(forKey: "download.api.key")
        return DownloadAPIConfig(enabled: enabled, endpoint: endpoint, apiKey: apiKey)
    }

    public static func save(enabled: Bool, endpoint: String, apiKey: String) {
        let d = UserDefaults.standard
        d.set(enabled, forKey: "download.api.enabled")
        d.set(endpoint.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "download.api.endpoint")
        d.set(apiKey, forKey: "download.api.key")
    }

    public static func reset() { save(enabled: false, endpoint: "", apiKey: "") }
}

enum DownloadAPIService {
    static func resolve(post: Post, config: DownloadAPIConfig, endpoint: URL) async throws -> [URL] {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let key = config.apiKey?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty {
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        let body: [String: Any] = [
            "url": post.webURL.absoluteString,
            "aweme_id": post.id,
            "type": post.isGallery ? "gallery" : "video"
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw AweError.failed("自定义 API 请求失败")
        }

        let object = try JSONSerialization.jsonObject(with: data)
        if let direct = extractDirectMedia(from: object, preferredGallery: post.isGallery) {
            return direct
        }
        throw AweError.failed("自定义 API 未返回可下载的媒体地址")
    }

    private static func extractDirectMedia(from object: Any, preferredGallery: Bool) -> [URL]? {
        if let string = object as? String, let url = URL(string: string), url.scheme != nil {
            return [url]
        }
        if let array = object as? [Any] {
            let urls = array.compactMap { item -> URL? in
                if let string = item as? String { return URL(string: string) }
                return extractDirectMedia(from: item, preferredGallery: preferredGallery)?.first
            }
            return urls.isEmpty ? nil : urls
        }
        guard let dict = object as? [String: Any] else { return nil }

        let keys = preferredGallery
            ? ["images", "image_urls", "image_url", "gallery", "pics", "covers"]
            : ["video_url", "video", "download_url", "downloadUrl", "play_url", "play", "url", "file"]
        for key in keys {
            guard let value = dict[key] else { continue }
            if let urls = extractDirectMedia(from: value, preferredGallery: preferredGallery), !urls.isEmpty {
                return urls
            }
        }
        for key in ["data", "result", "response", "body"] {
            if let value = dict[key], let urls = extractDirectMedia(from: value, preferredGallery: preferredGallery), !urls.isEmpty {
                return urls
            }
        }
        return nil
    }

    static func download(request: URLRequest,
                         fileProgress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            let delegate = DownloadProgressDelegate(
                progress: fileProgress,
                continuation: continuation
            )
            let configuration = URLSessionConfiguration.default
            let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
            delegate.session = session
            delegate.task = session.downloadTask(with: request)
            delegate.task?.resume()
        }
    }

    static func verify(_ url: URL) async throws -> Bool {
        guard FileManager.default.fileExists(atPath: url.path),
              let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
              (values.fileSize ?? 0) > 0 else { return false }
        return true
    }
}

private final class DownloadProgressDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let progress: @Sendable (Double) -> Void
    private let continuation: CheckedContinuation<URL, Error>
    var session: URLSession?
    var task: URLSessionDownloadTask?
    private var finished = false

    init(progress: @escaping @Sendable (Double) -> Void,
         continuation: CheckedContinuation<URL, Error>) {
        self.progress = progress
        self.continuation = continuation
    }

    func urlSession(_ session: URLSession,
                    downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { return }
        progress(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))
    }

    func urlSession(_ session: URLSession,
                    downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        guard !finished else { return }
        finished = true
        if let http = downloadTask.response as? HTTPURLResponse,
           !(200...299).contains(http.statusCode) {
            continuation.resume(throwing: AweError.failed("下载失败，请稍后重试"))
            session.finishTasksAndInvalidate()
            self.session = nil
            return
        }
        let destination = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(location.pathExtension)
        do {
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.copyItem(at: location, to: destination)
            progress(1)
            continuation.resume(returning: destination)
        } catch {
            continuation.resume(throwing: error)
        }
        session.finishTasksAndInvalidate()
        self.session = nil
    }

    func urlSession(_ session: URLSession,
                    task: URLSessionTask,
                    didCompleteWithError error: Error?) {
        guard let error, !finished else { return }
        finished = true
        continuation.resume(throwing: error)
        session.finishTasksAndInvalidate()
        self.session = nil
    }
}
