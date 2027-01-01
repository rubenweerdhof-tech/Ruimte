import AVKit
import Photos
import SwiftUI

/// Kleine weergave van een foto of video.
struct Thumb: View {
    let asset: PHAsset
    var side: CGFloat = 120
    @State private var image: UIImage?

    var body: some View {
        Color(.secondarySystemFill)
            .overlay {
                if let image { Image(uiImage: image).resizable().scaledToFill() }
            }
            .clipped()
            .contentShape(Rectangle())
            .task(id: asset.localIdentifier) { load() }
    }

    private func load() {
        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.isNetworkAccessAllowed = true
        PHImageManager.default().requestImage(
            for: asset, targetSize: CGSize(width: side * 3, height: side * 3),
            contentMode: .aspectFill, options: options) { result, _ in
            if let result { image = result }
        }
    }
}

struct SelectMark: View {
    let on: Bool
    var body: some View {
        Image(systemName: on ? "trash.circle.fill" : "circle")
            .font(.title2)
            .symbolRenderingMode(.palette)
            .foregroundStyle(.white, on ? Color.red : Color.white)
            .shadow(radius: 2)
            .padding(6)
    }
}

/// Foto of video groot bekijken.
struct PreviewSheet: View {
    let item: MediaItem
    @Environment(\.dismiss) private var dismiss
    @State private var player: AVPlayer?

    var body: some View {
        NavigationStack {
            Group {
                if item.asset.mediaType == .video {
                    if let player { VideoPlayer(player: player) } else { ProgressView() }
                } else {
                    FullImage(asset: item.asset)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle(sizeText(item.bytes))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Sluit") { dismiss() } }
            }
        }
        .task {
            if item.asset.mediaType == .video, let video = await PhotoOps.loadVideo(item.asset) {
                player = AVPlayer(playerItem: AVPlayerItem(asset: video))
            }
        }
        .onDisappear { player?.pause() }
    }
}

struct FullImage: View {
    let asset: PHAsset
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image { Image(uiImage: image).resizable().scaledToFit() } else { ProgressView() }
        }
        .task(id: asset.localIdentifier) {
            let options = PHImageRequestOptions()
            options.deliveryMode = .opportunistic
            options.isNetworkAccessAllowed = true
            PHImageManager.default().requestImage(
                for: asset, targetSize: CGSize(width: 1200, height: 1600),
                contentMode: .aspectFit, options: options) { result, _ in
                if let result { image = result }
            }
        }
    }
}

/// Balk onderin met wat je hebt gekozen.
struct DeleteBar: View {
    let count: Int
    let bytes: Int64
    var busy = false
    let action: () -> Void

    var body: some View {
        if count > 0 {
            Button(role: .destructive, action: action) {
                HStack {
                    if busy { ProgressView().tint(.white) }
                    Text("Verwijder \(count)")
                    Spacer()
                    Text(sizeText(bytes)).monospacedDigit()
                }
                .font(.headline)
                .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .disabled(busy)
            .padding(.horizontal)
            .padding(.vertical, 10)
            .background(.bar)
        }
    }
}

func durationText(_ seconds: Double) -> String {
    let s = Int(seconds.rounded())
    return String(format: "%d:%02d", s / 60, s % 60)
}
