import Foundation
import SwiftUI
import UIKit

/// 写真を上げる前に JPEG にする（Web 版 photo.ts / fit-size.ts と同じ縮め方）。
/// 普通の写真（縦横比 2 以下）は面積 ≤ 2048×2048、細長い画像は面積 ≤ 12MP・長辺 ≤ 16384px。品質 0.85。
/// 描き直すので EXIF（位置情報など）は落ちる。HEIC もここで JPEG になる
enum JPEG {
    static func fitSize(width: CGFloat, height: CGFloat) -> CGSize {
        guard width > 0, height > 0 else { return .zero }
        let aspect = max(width, height) / min(width, height)
        let maxArea: CGFloat = aspect > 2 ? 12_000_000 : 2048 * 2048
        let scale = min(1, 16384 / max(width, height), (maxArea / (width * height)).squareRoot())
        if scale >= 1 { return CGSize(width: width, height: height) }
        return CGSize(width: max(1, floor(width * scale)), height: max(1, floor(height * scale)))
    }

    static func make(from data: Data) throws -> Data {
        guard let image = UIImage(data: data) else { throw APIError.transport("写真を読めませんでした") }
        return try make(from: image)
    }

    /// クリップボードの貼り付け（UIPasteboard.images）など、既に UIImage になっているものから（二重に符号化しない）
    static func make(from image: UIImage) throws -> Data {
        let size = fitSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        guard size.width > 0 else { throw APIError.transport("写真の大きさを読めませんでした") }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let out = UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.85) { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            image.draw(in: CGRect(origin: .zero, size: size)) // 向き（EXIF の Orientation）は UIImage が反映する
        }
        return out
    }
}

/// 本文の写真（/api/photo/...）を認証つきで取って出す
@MainActor
final class PhotoCache {
    static let shared = PhotoCache()
    private let cache = NSCache<NSString, UIImage>()

    func image(_ path: String) async -> UIImage? {
        if let hit = cache.object(forKey: path as NSString) { return hit }
        guard let data = try? await API.shared.photoData(path: path), let img = UIImage(data: data) else { return nil }
        cache.setObject(img, forKey: path as NSString)
        return img
    }
}

struct RemotePhoto: View {
    let path: String
    var side: CGFloat = 72
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        ZStack {
            Rectangle().fill(Theme.line)
            if let image {
                Image(uiImage: image).resizable().scaledToFill().frame(width: side, height: side).clipped()
            } else if failed {
                Image(systemName: "photo").foregroundStyle(Theme.muted)
            } else {
                ProgressView()
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
        .overlay(RoundedRectangle(cornerRadius: Theme.radius).strokeBorder(Theme.line, lineWidth: Theme.hairline))
        .task(id: path) {
            image = await PhotoCache.shared.image(path)
            failed = image == nil
        }
    }
}


