import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// A club crest, resampled to the exact pixels it covers so it stays smooth at small sizes.
struct Crest: View {
    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.backgroundProminence) private var backgroundProminence
    @State private var loaded: (url: URL?, image: CGImage)?
    let team: Team
    let size: CGFloat

    /// Crests already prepared, so ones seen before appear without a flash of the placeholder.
    /// Older ones are dropped if there are ever far more than the app usually shows.
    private static let ready: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.totalCostLimit = 8 << 20
        return cache
    }()

    private struct Request: Hashable {
        let url: URL?
        let pixels: Int
        let isDark: Bool
        var key: NSString { "\(url?.absoluteString ?? "") \(pixels) \(isDark)" as NSString }
    }

    var body: some View {
        let request = Request(url: team.logo, pixels: Int((size * displayScale).rounded()),
                              // A selected sidebar row can be dark in light mode too.
                              isDark: colorScheme == .dark || backgroundProminence == .increased)
        Group {
            if let image = Self.ready.object(forKey: request.key) ?? (loaded?.url == team.logo ? loaded?.image : nil) {
                Image(decorative: image, scale: displayScale)
            } else {
                Image(systemName: "shield").resizable().scaledToFit().foregroundStyle(.tertiary)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
        .task(id: request) {
            guard Self.ready.object(forKey: request.key) == nil, let url = request.url else { return }
            // Tries again if the connection is down, or the placeholder would stay until the app reopens.
            for wait in [0, 5, 30, 120] {
                try? await Task.sleep(for: .seconds(wait))
                if Task.isCancelled { return }
                guard let image = await CrestLoader.shared.image(at: url, pixels: request.pixels, isDark: request.isDark) else { continue }
                Self.ready.setObject(image, forKey: request.key, cost: image.bytesPerRow * image.height)
                if !Task.isCancelled { loaded = (url, image) }
                return
            }
        }
    }
}

extension Crest {
    static func clearDownloads() { CrestLoader.clearDownloads() }

    /// Saves the crest as a picture for a notification, which macOS then moves to its own store.
    static func file(of team: Team, isDark: Bool) async -> URL? {
        guard let logo = team.logo, let image = await CrestLoader.shared.image(at: logo, pixels: 256, isDark: isDark) else { return nil }
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).png")
        guard let output = CGImageDestinationCreateWithURL(file as CFURL, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(output, image, nil)
        return CGImageDestinationFinalize(output) ? file : nil
    }
}

/// Downloads and resizes crests. The originals are kept on disk, not in memory.
private actor CrestLoader {
    static let shared = CrestLoader()

    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.urlCache = URLCache(memoryCapacity: 0, diskCapacity: 50 << 20)
        return URLSession(configuration: config)
    }()

    static func clearDownloads() { session.configuration.urlCache?.removeAllCachedResponses() }

    /// Downloads under way, shared by every size of the same crest.
    private var downloads: [URL: Task<Data?, Never>] = [:]
    /// Crests that don't exist, so they aren't asked for again.
    private var missing: Set<URL> = []

    func image(at url: URL, pixels: Int, isDark: Bool) async -> CGImage? {
        // Most clubs have a second crest drawn for dark backgrounds.
        var data: Data?
        if isDark, let darkURL = URL(string: url.absoluteString.replacingOccurrences(of: "/500/", with: "/500-dark/")) {
            data = await download(darkURL)
        }
        if data == nil { data = await download(url) }
        guard let data else { return nil }
        return Self.resize(data, pixels: pixels, isDark: isDark)
    }

    private func download(_ url: URL) async -> Data? {
        if missing.contains(url) { return nil }
        let download = downloads[url] ?? Task {
            defer { downloads[url] = nil }
            guard let (data, response) = try? await Self.session.data(from: url) else { return nil }
            let status = (response as? HTTPURLResponse)?.statusCode
            if status == 404 { missing.insert(url) }
            return status == 200 ? data : nil
        }
        downloads[url] = download
        return await download.value
    }

    /// Fits the crest in a square, aligned to whole pixels. Halving in steps averages every
    /// source pixel, which avoids the jagged edges of one large reduction.
    private static func resize(_ data: Data, pixels: Int, isDark: Bool) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              var image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        while max(image.width, image.height) >= pixels * 4 {
            guard let half = draw(image, width: image.width / 2, height: image.height / 2) else { break }
            image = half
        }
        guard let crest = draw(image, width: pixels, height: pixels) else { return nil }
        return isDark && brightness(of: crest) < 0.32 ? outlined(crest) : crest
    }

    /// The average brightness of the visible parts, from 0 to 1.
    private static func brightness(of image: CGImage) -> Double {
        guard let data = image.dataProvider?.data as Data? else { return 1 }
        var light = 0.0, alpha = 0.0
        for y in 0..<image.height {
            for x in 0..<image.width {
                let i = y * image.bytesPerRow + x * 4
                light += 0.2126 * Double(data[i]) + 0.7152 * Double(data[i + 1]) + 0.0722 * Double(data[i + 2])
                alpha += Double(data[i + 3])
            }
        }
        return alpha > 0 ? light / alpha : 1
    }

    /// Adds a thin light edge, so a dark crest stands out on a dark background.
    private static func outlined(_ image: CGImage) -> CGImage? {
        guard let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height).insetBy(dx: 1, dy: 1)
        context.interpolationQuality = .high
        context.setShadow(offset: .zero, blur: 2, color: CGColor(gray: 1, alpha: 1))
        // Each pass strengthens the edge without touching the crest itself.
        for _ in 0..<3 { context.draw(image, in: bounds) }
        return context.makeImage()
    }

    private static func draw(_ image: CGImage, width: Int, height: Int) -> CGImage? {
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        let scale = min(Double(width) / Double(image.width), Double(height) / Double(image.height))
        let fitted = CGSize(width: (Double(image.width) * scale).rounded(),
                            height: (Double(image.height) * scale).rounded())
        context.draw(image, in: CGRect(x: ((Double(width) - fitted.width) / 2).rounded(.down),
                                       y: ((Double(height) - fitted.height) / 2).rounded(.down),
                                       width: fitted.width, height: fitted.height))
        return context.makeImage()
    }
}
