import SwiftUI
import UIKit

extension FavoriteCellView {
    func renderImageIfNeeded() {
        loadTask?.cancel()
        guard renderedImage == nil else { return }

        if let localURL = favorite.resolvedLocalImageURL,
           let localImage = UIImage(contentsOfFile: localURL.path) {
            renderedImage = localImage; isLoading = false
            return
        }

        guard let url = imageURL else { isLoading = false; return }

        isLoading = true
        loadTask = Task {
            let resolved: UIImage?
            if let cached = await imageLoader.cachedImage(for: url) {
                resolved = cached
            } else {
                resolved = try? await imageLoader.load(url: url)
            }
            if Task.isCancelled { return }
            await MainActor.run {
                if let resolved {
                    renderedImage = resolved
                    persistImageIfNeeded(from: resolved)
                }
                isLoading = false
            }
        }
    }

    private func persistImageIfNeeded(from image: UIImage) {
        if let localURL = favorite.resolvedLocalImageURL,
           FileManager.default.fileExists(atPath: localURL.path) {
            return
        }
        let callback = onImageDataResolved
        DispatchQueue.global(qos: .utility).async {
            guard let imageData = image.jpegData(compressionQuality: 0.88) else { return }
            DispatchQueue.main.async { callback?(imageData) }
        }
    }
}
