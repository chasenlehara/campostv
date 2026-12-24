import SwiftUI
import ImageIO

/// Loads posters small enough for the screen, so long shelves stay smooth and light on memory.
actor Pictures {
    static let shared = Pictures()
    private let memory: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.totalCostLimit = 120 << 20
        return c
    }()
    private var busy: [String: Task<UIImage?, Never>] = [:]
    private var missing: Set<String> = []
    private let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.urlCache = URLCache(memoryCapacity: 8 << 20, diskCapacity: 300 << 20)
        c.requestCachePolicy = .returnCacheDataElseLoad
        c.timeoutIntervalForRequest = 20
        c.httpMaximumConnectionsPerHost = 6
        return URLSession(configuration: c)
    }()

    func image(_ address: String, pixels: Int) async -> UIImage? {
        let key = "\(pixels) \(address)"
        if let i = memory.object(forKey: key as NSString) { return i }
        if missing.contains(address) { return nil }
        if let t = busy[key] { return await t.value }
        guard let url = URL(string: address) else { return nil }
        let session = session
        let t = Task.detached(priority: .utility) { () -> UIImage? in
            guard let (data, _) = try? await session.data(from: url) else { return nil }
            return Self.shrink(data, pixels)
        }
        busy[key] = t
        let image = await t.value
        busy[key] = nil
        if let image { memory.setObject(image, forKey: key as NSString, cost: Int(image.size.width * image.size.height * 4)) } else { missing.insert(address) }
        return image
    }

    private static func shrink(_ data: Data, _ pixels: Int) -> UIImage? {
        guard let s = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let o: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: pixels]
        return CGImageSourceCreateThumbnailAtIndex(s, 0, o as CFDictionary).map { UIImage(cgImage: $0) }
    }
}

/// A picture that fills its frame, with drawn artwork behind it until (or in case) it never arrives.
struct Picture: View {
    var address: String
    var name: String
    var pixels = 480
    var fit = false
    var showName = true
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                if fit { Image(uiImage: image).resizable().scaledToFit().padding(14) } else { Color.clear.overlay { Image(uiImage: image).resizable().scaledToFill() }.clipped() }
            } else if fit {
                Text(name).font(.subheadline.weight(.semibold)).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7).padding(10)
            } else {
                Artwork(name: name, showName: showName)
            }
        }
        .task(id: address) {
            image = nil
            if !address.isEmpty { image = await Pictures.shared.image(address, pixels: pixels) }
        }
        .accessibilityHidden(true)
    }
}

/// A calm gradient made from the title, for titles without a poster.
struct Artwork: View {
    var name: String
    var showName = true

    var body: some View {
        let hue = Double(name.unicodeScalars.reduce(UInt32(7)) { ($0 &* 31 &+ $1.value) % 360 }) / 360
        ZStack(alignment: .bottomLeading) {
            LinearGradient(colors: [Color(hue: hue, saturation: 0.55, brightness: 0.42), Color(hue: (hue + 0.08).truncatingRemainder(dividingBy: 1), saturation: 0.7, brightness: 0.14)], startPoint: .topLeading, endPoint: .bottomTrailing)
            if showName { Text(name).font(.headline).lineLimit(4).minimumScaleFactor(0.6).padding(10) }
        }
    }
}
