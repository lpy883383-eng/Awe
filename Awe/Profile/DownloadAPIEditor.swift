// SPDX-License-Identifier: GPL-3.0-only
import AweCore
import SwiftUI

struct DownloadAPIEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var settings: DownloadAPIProfileSettings
    @State private var testing = false
    @State private var testMessage: String?
    @State private var testSucceeded = false
    @State private var testShareLink = ""
    @State private var testMediaType: DownloadAPIMediaType = .video
    @State private var testURLs: [URL] = []
    @State private var saveError: String?
    private let onSave: (DownloadAPIProfileSettings) throws -> Void

    init(
        settings: DownloadAPIProfileSettings,
        onSave: @escaping (DownloadAPIProfileSettings) throws -> Void
    ) {
        _settings = State(initialValue: settings)
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("接口") {
                    TextField("名称", text: profile(\.name))
                    TextField("API 地址", text: profile(\.endpoint))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    Picker("请求方式", selection: profile(\.method)) {
                        Text("GET").tag(DownloadAPIHTTPMethod.get)
                        Text("POST").tag(DownloadAPIHTTPMethod.post)
                    }
                    TextField("JSON 返回字段路径（可选）", text: profile(\.responsePath))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Text("支持 data.video.url、data.images[*].url 或 data.images[0].url。留空时尝试常见字段名。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("请求参数 JSON") {
                    TextEditor(text: $settings.parametersJSON)
                        .font(.system(.footnote, design: .monospaced))
                        .frame(minHeight: 130)
                    Text("GET 将参数加入查询字符串；POST 以 JSON 发送。可用 {{url}}、{{aweme_id}} 和 {{type}} 作为作品信息占位符。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("请求 Headers JSON") {
                    TextEditor(text: $settings.headersJSON)
                        .font(.system(.footnote, design: .monospaced))
                        .frame(minHeight: 110)
                    Text("填写 JSON 字符串字典；Cookie Header 会被拒绝，避免转发抖音登录凭据。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("身份验证") {
                    Picker("认证方式", selection: profile(\.authentication)) {
                        Text("无").tag(DownloadAPIAuthentication.none)
                        Text("API Key").tag(DownloadAPIAuthentication.apiKey)
                        Text("Bearer Token").tag(DownloadAPIAuthentication.bearer)
                    }
                    if settings.profile.authentication == .apiKey {
                        TextField("API Key Header", text: profile(\.apiKeyHeader))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        SecureField("API Key", text: $settings.credential)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    } else if settings.profile.authentication == .bearer {
                        SecureField("Bearer Token", text: $settings.credential)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    Text("参数、Headers 和凭据均保存在本机钥匙串。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("解析测试") {
                    TextField("作品分享链接", text: $testShareLink)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    Picker("媒体类型", selection: $testMediaType) {
                        Text("视频").tag(DownloadAPIMediaType.video)
                        Text("图集").tag(DownloadAPIMediaType.gallery)
                    }
                    Button(testing ? "解析中…" : "测试解析") { testConnection() }
                        .disabled(testing)
                    if let testMessage {
                        Text(testMessage)
                            .font(.caption)
                            .foregroundStyle(testSucceeded ? Color.green : Color.red)
                    }
                    if !testURLs.isEmpty {
                        Text("解析结果")
                            .font(.caption.weight(.semibold))
                        ForEach(testURLs, id: \.absoluteString) { url in
                            Link(url.absoluteString, destination: url)
                                .font(.caption)
                                .foregroundStyle(.green)
                        }
                    }
                    if let saveError {
                        Text(saveError).font(.caption).foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("自定义下载接口")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                }
            }
        }
    }

    private func profile<Value>(_ keyPath: WritableKeyPath<DownloadAPIProfile, Value>) -> Binding<Value> {
        Binding(
            get: { settings.profile[keyPath: keyPath] },
            set: { settings.profile[keyPath: keyPath] = $0 }
        )
    }

    private func testConnection() {
        testing = true
        testMessage = nil
        testSucceeded = false
        Task {
            defer { testing = false }
            do {
                try DownloadAPIProfileStore.validate(settings)
                let urls = try await DownloadAPIService.testResolve(
                    shareLink: testShareLink,
                    mediaType: testMediaType,
                    settings: settings
                )
                testURLs = urls
                testMessage = "解析成功，共 \(urls.count) 个媒体地址"
                testSucceeded = true
            } catch {
                testURLs = []
                testMessage = error.localizedDescription
                testSucceeded = false
            }
        }
    }

    private func save() {
        do {
            try DownloadAPIProfileStore.validate(settings)
            try onSave(settings)
            dismiss()
        } catch {
            saveError = error.localizedDescription
        }
    }
}
