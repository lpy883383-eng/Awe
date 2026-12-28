// SPDX-License-Identifier: GPL-3.0-only
import AweCore
import Photos
import SwiftUI

@MainActor
@Observable
final class DownloadProgressState {
    static let shared = DownloadProgressState()
    var isDownloading = false
    var progress = 0.0
    var title = ""

    func begin(_ title: String) {
        self.title = title
        progress = 0
        isDownloading = true
    }

    func update(_ progress: Double) { self.progress = min(max(progress, 0), 1) }

    func finish(_ title: String = "") {
        isDownloading = false
        progress = 1
        self.title = title
    }
}

struct DownloadProgressView: View {
    @State private var state = DownloadProgressState.shared

    var body: some View {
        if state.isDownloading {
            VStack(spacing: 8) {
                HStack {
                    Text(state.title)
                    Spacer()
                    Text("\(Int(state.progress * 100))%").monospacedDigit()
                }
                ProgressView(value: state.progress)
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
        try await PHPhotoLibrary.shared().performChanges {
            for f in r.files {
                if r.isVideo { PHAssetCreationRequest.creationRequestForAssetFromVideo(atFileURL: f) }
                else { PHAssetCreationRequest.creationRequestForAssetFromImage(atFileURL: f) }
            }
        }
    }
}
