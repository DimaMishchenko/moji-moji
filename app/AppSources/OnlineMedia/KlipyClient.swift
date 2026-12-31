import Foundation
import ImageIO
import UniformTypeIdentifiers

nonisolated enum KlipyCatalog: String, CaseIterable, Sendable {
  case gifs, stickers

  fileprivate var itemType: String {
    switch self {
    case .gifs: "gif"
    case .stickers: "sticker"
    }
  }
}

nonisolated struct KlipyItem: Identifiable, Hashable, Sendable {
  let id: String
  let title: String
  let attribution: String?
  let stillURL: URL?
  let previewURL: URL
  let originalURL: URL
  let aspectRatio: CGFloat?

  func previewURLs(reduceMotion: Bool) -> [URL] {
    guard let stillURL, stillURL != previewURL else { return [previewURL] }
    return reduceMotion ? [stillURL, previewURL] : [previewURL, stillURL]
  }
}

nonisolated struct KlipyPage: Equatable, Sendable {
  let items: [KlipyItem]
  let hasNext: Bool
}

nonisolated fileprivate enum KlipyRendition {
  case preview, original

  var byteLimit: Int { (self == .preview ? 4 : 16) * 1024 * 1024 }
  var dimensionLimit: Int { self == .preview ? 1024 : 4096 }
  var types: [UTType] {
    self == .preview ? [.gif, .webP, .png, .jpeg] : [.gif, .webP, .png]
  }
}

nonisolated struct KlipyMedia: Sendable {
  let data: Data
  let typeIdentifier: String
  let stillFrame: CGImage?

  fileprivate init(data: Data, rendition: KlipyRendition) throws {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
      let type = CGImageSourceGetType(source) as String?,
      rendition.types.contains(where: { $0.identifier == type }),
      CGImageSourceGetStatus(source) == .statusComplete, CGImageSourceGetCount(source) > 0,
      let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
      let width = properties[kCGImagePropertyPixelWidth] as? Int, width > 0,
      let height = properties[kCGImagePropertyPixelHeight] as? Int, height > 0
    else { throw KlipyError.invalidResponse }
    guard max(width, height) <= rendition.dimensionLimit else { throw KlipyError.tooLarge }
    guard let firstFrame = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
      throw KlipyError.invalidResponse
    }
    self.data = data
    self.typeIdentifier = type
    if rendition == .preview && !Self.canAnimate(source, width: width, height: height) {
      stillFrame = firstFrame
    } else {
      stillFrame = nil
    }
  }

  private static func canAnimate(_ source: CGImageSource, width: Int, height: Int) -> Bool {
    let frames = CGImageSourceGetCount(source)
    guard frames > 1 else { return true }
    guard frames <= 240 else { return false }
    let pixelsPerFrame = 12_000_000 / frames
    var canvasWidth = width
    var canvasHeight = height
    guard canvasWidth * canvasHeight <= pixelsPerFrame else { return false }
    for index in 1..<frames {
      guard
        let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
        let w = properties[kCGImagePropertyPixelWidth] as? Int, w > 0,
        w <= KlipyRendition.preview.dimensionLimit,
        let h = properties[kCGImagePropertyPixelHeight] as? Int, h > 0,
        h <= KlipyRendition.preview.dimensionLimit
      else { return false }
      canvasWidth = max(canvasWidth, w)
      canvasHeight = max(canvasHeight, h)
      if canvasWidth * canvasHeight > pixelsPerFrame { return false }
    }
    return true
  }
}

nonisolated enum KlipyError: Error, Equatable {
  case rateLimited
  case unauthorized
  case offline
  case unavailable
  case invalidResponse
  case tooLarge
}

nonisolated struct KlipyClient: Sendable {
  static let pageSize = 24
  private let apiKey: String
  private let configuration: @Sendable () -> URLSessionConfiguration

  init(
    apiKey: String,
    configuration: @escaping @Sendable () -> URLSessionConfiguration = { .ephemeral }
  ) {
    self.apiKey = apiKey
    self.configuration = configuration
  }

  static func acceptsKey(_ key: String) -> Bool {
    !key.isEmpty && key != "." && key != ".." && key.utf8.allSatisfy { (33...126).contains($0) }
  }

  @concurrent func items(
    in catalog: KlipyCatalog, query: String, page: Int, locale: String
  ) async throws -> KlipyPage {
    guard Self.acceptsKey(apiKey) else { throw KlipyError.unauthorized }
    guard page > 0, let query = EmojiSearchQuery.normalized(query),
      let endpoint = URL(string: "https://api.klipy.com/api/v1")?
        .appending(component: apiKey)
        .appending(component: catalog.rawValue)
        .appending(component: query.isEmpty ? "trending" : "search"),
      var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)
    else { throw KlipyError.invalidResponse }

    var parameters = [
      URLQueryItem(name: "page", value: String(page)),
      URLQueryItem(name: "per_page", value: String(Self.pageSize)),
      URLQueryItem(name: "content_filter", value: "high")
    ]
    if !query.isEmpty { parameters.append(URLQueryItem(name: "q", value: query)) }
    let language = Locale.Language(
      identifier: Locale.Language(identifier: locale).maximalIdentifier)
    if let code = language.languageCode?.identifier, code.count == 2,
      let region = language.region?.identifier, region.count == 2
    {
      parameters.append(URLQueryItem(name: "locale", value: "\(code)_\(region)"))
    }
    components.queryItems = parameters
    let encoded = components.percentEncodedQuery
    components.percentEncodedQuery = encoded?.replacingOccurrences(of: "+", with: "%2B")
    guard let url = components.url else { throw KlipyError.invalidResponse }
    let data = try await load(
      url, accept: "application/json", byteLimit: EmojiOnlineHTTP.maximumResponseBytes)
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    guard let response = try? decoder.decode(Response.self, from: data), response.result else {
      throw KlipyError.invalidResponse
    }
    let items = try response.data.data.compactMap { try $0.item(in: catalog) }
    return KlipyPage(items: items, hasNext: response.data.hasNext && !items.isEmpty)
  }

  @concurrent func media(_ url: URL) async throws -> KlipyMedia {
    try await loadMedia(url, rendition: .original)
  }

  @concurrent func preview(_ url: URL) async throws -> KlipyMedia {
    try await loadMedia(url, rendition: .preview)
  }

  private func loadMedia(_ url: URL, rendition: KlipyRendition) async throws -> KlipyMedia {
    guard Self.isMediaURL(url) else { throw KlipyError.invalidResponse }
    let accept = rendition.types.compactMap(\.preferredMIMEType).joined(separator: ", ")
    let data = try await load(url, accept: accept, byteLimit: rendition.byteLimit)
    return try KlipyMedia(data: data, rendition: rendition)
  }

  private static func isMediaURL(_ url: URL) -> Bool {
    guard url.scheme == "https", url.user == nil, url.password == nil,
      url.port == nil || url.port == 443, let host = url.host?.lowercased()
    else { return false }
    return ["static.klipy.com", "static1.klipy.com", "static2.klipy.com"].contains(host)
  }

  private func load(_ url: URL, accept: String, byteLimit: Int) async throws -> Data {
    var request = URLRequest(
      url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
    request.setValue(accept, forHTTPHeaderField: "Accept")
    do {
      return try await EmojiOnlineHTTP.withResponse(
        request, configuration: configuration(), byteLimit: byteLimit
      ) { bytes, response in
        switch response.statusCode {
        case 200: return try await EmojiOnlineHTTP.read(bytes, byteLimit: byteLimit)
        case 401, 403: throw KlipyError.unauthorized
        case 429: throw KlipyError.rateLimited
        default: throw KlipyError.unavailable
        }
      }
    } catch {
      if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled
      {
        throw CancellationError()
      }
      if let error = error as? KlipyError { throw error }
      if (error as? EmojiOnlineSearchError) == .responseTooLarge { throw KlipyError.tooLarge }
      if let code = (error as? URLError)?.code { throw URLError(code) }
      throw KlipyError.unavailable
    }
  }

  private struct Response: Decodable {
    let result: Bool
    let data: Page

    struct Page: Decodable {
      let data: [Item]
      let hasNext: Bool
    }
  }

  private struct Item: Decodable {
    let id: Int64
    let type: String
    let title: String?
    let slug: String?
    let username: String?
    let source: String?
    let file: [String: Formats]

    struct Formats: Decodable {
      let gif: Variant?
      let webp: Variant?
      let png: Variant?
      let jpg: Variant?

      struct Variant: Decodable {
        let url: URL
        let size: Int?
        let width: Int?
        let height: Int?

        private enum CodingKeys: String, CodingKey { case url, size, width, height }

        init(from decoder: Decoder) throws {
          let fields = try decoder.container(keyedBy: CodingKeys.self)
          url = try fields.decode(URL.self, forKey: .url)
          size = try fields.decodeIfPresent(Int.self, forKey: .size)
          width = try? fields.decode(Int.self, forKey: .width)
          height = try? fields.decode(Int.self, forKey: .height)
        }

        func fitting(_ rendition: KlipyRendition) -> Self? {
          guard (size ?? 0) <= rendition.byteLimit,
            max(width ?? 0, height ?? 0) <= rendition.dimensionLimit
          else { return nil }
          return self
        }

        var aspectRatio: CGFloat? {
          guard let width, let height, width > 0, height > 0 else { return nil }
          return CGFloat(width) / CGFloat(height)
        }
      }

      var animation: Variant? {
        gif?.fitting(.original) ?? webp?.fitting(.original)
      }
    }

    func item(in catalog: KlipyCatalog) throws -> KlipyItem? {
      guard type == catalog.itemType else { throw KlipyError.invalidResponse }
      let previews = ["sm", "xs", "md", "hd"].compactMap { file[$0] }
      let originals = ["hd", "md", "sm", "xs"].compactMap { file[$0] }
      guard
        originals.contains(where: {
          $0.gif != nil || $0.webp != nil || (catalog == .stickers && $0.png != nil)
        })
      else { throw KlipyError.invalidResponse }
      for formats in originals {
        for case let variant? in [formats.gif, formats.webp, formats.jpg, formats.png] {
          guard isMediaURL(variant.url) else { throw KlipyError.invalidResponse }
        }
      }
      let still: Formats.Variant?
      switch catalog {
      case .gifs:
        let thumbnails = [file["sm"], file["md"]].compactMap { $0?.jpg?.fitting(.preview) }
        still =
          thumbnails.max { ($0.width ?? 0) < ($1.width ?? 0) }
          ?? previews.compactMap { $0.jpg?.fitting(.preview) }.first
      case .stickers:
        still = previews.compactMap { $0.png?.fitting(.preview) }.first
      }
      let staticSticker =
        catalog == .stickers ? originals.compactMap { $0.png?.fitting(.original) }.first : nil
      let animation =
        previews.compactMap { $0.gif?.fitting(.preview) ?? $0.webp?.fitting(.preview) }.first
      guard let preview = animation ?? still,
        let original = originals.compactMap(\.animation).first ?? staticSticker
      else { return nil }
      let credits = [username, source]
        .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }
      let caption = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      let fallback =
        slug?.replacingOccurrences(of: "-", with: " ")
        .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      return KlipyItem(
        id: String(id), title: caption.isEmpty ? fallback : caption,
        attribution: credits.isEmpty ? nil : credits.joined(separator: " · "),
        stillURL: still?.url, previewURL: preview.url, originalURL: original.url,
        aspectRatio: preview.aspectRatio ?? still?.aspectRatio ?? original.aspectRatio)
    }
  }
}
