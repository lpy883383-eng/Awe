// SPDX-License-Identifier: GPL-3.0-only
import AweCore
import Photos
import SwiftUI

@MainActor
@Observable
final class DownloadProgressState {
    static let shared = DownloadProgressState()
    var isVisible = false
    var isDownloading = false
    var progress = 0.0
    var title = ""
    var errorMessage: String?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var retryAction: (@MainActor () -> Void)?
    @ObservationIgnored private var activeID: UUID?

    func start(
        title: String,
        retry: @escaping @MainActor () -> Void,
        onSuccess: @escaping @MainActor () -> Void,
        operation: @escaping @MainActor () async throws -> Void
    ) -> Bool {
        guard !isDownloading else { return false }
        let id = UUID()
        activeID = id
        isVisible = true
        isDownloading = true
        self.title = title
        progress = 0
        errorMessage = nil
        retryAction = retry
        task = Task { [weak self] in
            do {
                try await operation()
                guard let self, self.activeID == id else { return }
                self.dismiss()
                onSuccess()
            } catch {
                guard let self, self.activeID == id else { return }
                self.isDownloading = false
                self.task = nil
                if Task.isCancelled || error is CancellationError {
                    self.title = "下载已取消"
                    self.errorMessage = nil
                    self.retryAction = nil
                } else {
                    self.title = "下载失败"
                    self.errorMessage = error.localizedDescription
                }
            }
        }
        return true
    }

    func update(_ progress: Double) { self.progress = max(self.progress, min(max(progress, 0), 1)) }

    func cancel() { task?.cancel() }

    func retry() {
        let action = retryAction
        dismiss()
        action?()
    }

    func dismiss() {
        task = nil
        activeID = nil
        retryAction = nil
        isVisible = false
        isDownloading = false
        errorMessage = nil
        progress = 0
        title = ""
    }
}

struct DownloadProgressView: View {
    @State private var state = DownloadProgressState.shared

    var body: some View {
        if state.isVisible {
            VStack(spacing: 8) {
                HStack {
                    Text(state.title)
                    Spacer()
                    if state.isDownloading {
                        Text("\(Int(state.progress * 100))%").monospacedDigit()
                        Button("取消") { state.cancel() }
                    } else {
                        Button("关闭") { state.dismiss() }
                    }
                }
                if state.isDownloading {
                    ProgressView(value: state.progress)
                } else if let errorMessage = state.errorMessage {
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button("重试", systemImage: "arrow.clockwise") { state.retry() }
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            .font(.footnote.weight(.semibold))
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: 280)
            .glassEffect(.regular, in: .rect(cornerRadius: 16))
            .padding(.bottom, 20)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .animation(.smooth, value: state.isDownloading)
        }
    }
}

enum PhotoSaver {
    static func save(_ post: Post) async throws {
        try await save(post, custom: false)
    }

    static func save(_ post: Post, custom: Bool) async throws {
        guard await PHPhotoLibrary.requestAuthorization(for: .addOnly) == .authorized else {
            throw AweError.failed("请在「设置」中允许添加照片")
        }
        let r: (files: [URL], isVideo: Bool)
        if custom {
            r = try await AweClient.shared.downloadCustom(post) { fraction in
                Task { @MainActor in DownloadProgressState.shared.update(fraction) }
            }
        } else {
            r = try await AweClient.shared.downloadNative(post) { fraction in
                Task { @MainActor in DownloadProgressState.shared.update(fraction) }
            }
        }
        let temporaryDirectory = FileManager.default.temporaryDirectory.standardizedFileURL.path + "/"
        defer {
            for file in r.files where file.standardizedFileURL.path.hasPrefix(temporaryDirectory) {
                try? FileManager.default.removeItem(at: file)
            }
        }
        try Task.checkCancellation()
        try await PHPhotoLibrary.shared().performChanges {
            for f in r.files {
                if r.isVideo { PHAssetCreationRequest.creationRequestForAssetFromVideo(atFileURL: f) }
                else { PHAssetCreationRequest.creationRequestForAssetFromImage(atFileURL: f) }
            }
        }
    }
}
