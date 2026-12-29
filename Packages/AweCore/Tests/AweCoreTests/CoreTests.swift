// SPDX-License-Identifier: GPL-3.0-only
import Foundation
import Testing
@testable import AweCore

struct DownloadAPIConfigurationTests {
    @Test func getRequestUsesCustomParametersHeadersAndAPIKey() throws {
        let settings = DownloadAPIProfileSettings(
            profile: DownloadAPIProfile(
                name: "test",
                endpoint: "https://api.example.test/download?version=1",
                method: .get,
                authentication: .apiKey,
                apiKeyHeader: "X-API-Key"
            ),
            parametersJSON: #"{"share":"{{url}}","kind":"{{type}}","count":2}"#,
            headersJSON: #"{"X-Trace":"{{aweme_id}}"}"#,
            credential: "secret"
        )
        let request = try DownloadAPIService.makeRequest(
            settings: settings,
            values: ["url": "https://www.douyin.com/video/1", "aweme_id": "1", "type": "video"]
        )
        let query = URLComponents(url: try #require(request.url), resolvingAgainstBaseURL: false)?.queryItems ?? []

        #expect(request.httpMethod == "GET")
        #expect(query.contains(URLQueryItem(name: "version", value: "1")))
        #expect(query.contains(URLQueryItem(name: "share", value: "https://www.douyin.com/video/1")))
        #expect(query.contains(URLQueryItem(name: "count", value: "2")))
        #expect(request.value(forHTTPHeaderField: "X-Trace") == "1")
        #expect(request.value(forHTTPHeaderField: "X-API-Key") == "secret")
        #expect(request.value(forHTTPHeaderField: "Cookie") == nil)
    }

    @Test func postRequestBuildsJSONAndBearerAuthorization() throws {
        let settings = DownloadAPIProfileSettings(
            profile: DownloadAPIProfile(
                name: "test",
                endpoint: "https://api.example.test/download",
                method: .post,
                authentication: .bearer
            ),
            credential: "token"
        )
        let request = try DownloadAPIService.makeRequest(
            settings: settings,
            values: ["url": "https://www.douyin.com/video/2", "aweme_id": "2", "type": "gallery"]
        )
        let body = try #require(request.httpBody)
        let object = try #require(JSONSerialization.jsonObject(with: body) as? [String: String])

        #expect(request.httpMethod == "POST")
        #expect(object["url"] == "https://www.douyin.com/video/2")
        #expect(object["aweme_id"] == "2")
        #expect(object["type"] == "gallery")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer token")
    }

    @Test func responsePathSelectsArrayMediaURLs() throws {
        let data = Data(#"{"data":{"images":[{"url":"https://cdn.example.test/1.jpg"},{"url":"https://cdn.example.test/2.jpg"}]}}"#.utf8)
        let object = try JSONSerialization.jsonObject(with: data)
        let values = DownloadAPIService.value(at: "$.data.images[*].url", in: object)

        #expect(values.compactMap { $0 as? String } == [
            "https://cdn.example.test/1.jpg",
            "https://cdn.example.test/2.jpg"
        ])
    }

    @Test func invalidEndpointAndCookieHeaderAreRejected() throws {
        var invalidEndpoint = DownloadAPIProfileSettings(
            profile: DownloadAPIProfile(name: "test", endpoint: "file:///tmp/parse")
        )
        #expect(throws: AweError.self) {
            try DownloadAPIService.makeRequest(settings: invalidEndpoint, values: [:])
        }

        invalidEndpoint.profile.endpoint = "https://api.example.test/parse"
        invalidEndpoint.headersJSON = #"{"cOoKiE":"session=must-not-be-sent"}"#
        #expect(throws: AweError.self) {
            try DownloadAPIService.makeRequest(settings: invalidEndpoint, values: [:])
        }
    }

    @Test func cookieHeadersAreRejectedAndEndpointIsNotPersisted() throws {
        let settings = DownloadAPIProfileSettings(
            profile: DownloadAPIProfile(name: "test", endpoint: "https://api.example.test/?token=do-not-persist"),
            headersJSON: #"{"Cookie":"sessionid=do-not-send"}"#
        )
        var rejectedCookie = false
        do {
            _ = try DownloadAPIService.makeRequest(settings: settings, values: [:])
        } catch {
            rejectedCookie = true
        }
        let encodedProfile = try JSONEncoder().encode(settings.profile)
        let serializedProfile = String(decoding: encodedProfile, as: UTF8.self)

        #expect(rejectedCookie)
        #expect(!serializedProfile.contains("do-not-persist"))
    }
}

/// 真连抖音的只读检查（不登录、不发任何写请求）
@MainActor
struct LiveReadTests {
    @Test func guestFeed() async throws {
        let b = DouyinBridge()
        let t = Date()
        let page = try await b.fetchFeed()
        print("FEED n=\(page.items.count) more=\(page.hasMore) ms=\(Int(Date().timeIntervalSince(t) * 1000)) web=\(b.webIfLoaded != nil)")
        for a in page.items.prefix(6) {
            print("· \(a.id) \(Int(a.width))x\(Int(a.height)) dur=\(a.duration) gears=\(a.gears?.map(\.res) ?? []) img=\(a.images.count) play=\(a.play?.prefix(60) ?? "-") live=\(a.live != nil) ad=\(a.isAd ?? false)")
        }
        #expect(!page.items.isEmpty)
        if let a = page.items.first(where: { $0.stats.comment > 0 }) {
            let c = try await b.fetchComments(a.id, cursor: 0)
            print("COMMENTS n=\(c.items.count) total=\(c.total) web=\(b.webIfLoaded != nil)")
        }
    }
}
