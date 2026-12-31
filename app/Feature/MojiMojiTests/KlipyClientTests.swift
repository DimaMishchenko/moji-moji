import AppKit
import Foundation
import ImageIO
import Synchronization
import Testing
import UniformTypeIdentifiers

@testable import MojiMoji

@Suite(.serialized)
struct KlipyClientTests {
  private let sticker = """
    {
      "id": 6914457558367152, "slug": "grrr-rawr", "type": "sticker", "title": "Grrr Rawr",
      "file": {
        "sm": {
          "png": {"url": "https://static.klipy.com/s.png"},
          "gif": {"url": "https://static1.klipy.com/s.gif"}
        },
        "hd": {
          "gif": {"url": "https://static2.klipy.com/o.gif?a=1&b=x%2By", "size": 93112},
          "webp": {"url": "https://static.klipy.com/o.webp", "size": 42122}
        }
      }
    }
    """

  private let gifItem = """
    {
      "id": 8041071659142944, "slug": "wave", "type": "gif", "title": "Wave",
      "file": {
        "sm": {
          "jpg": {"url": "https://static.klipy.com/s.jpg?a=1&b=x%2By", "size": 8560},
          "gif": {"url": "https://static1.klipy.com/s.gif"}
        },
        "hd": {
          "jpg": {"url": "https://static.klipy.com/o.jpg"},
          "mp4": {"url": "https://static.klipy.com/o.mp4"},
          "gif": {"url": "https://static2.klipy.com/o.gif"}
        }
      }
    }
    """

  @Test func trendingPreservesOrderCreditsAndMediaURLs() async throws {
    let second = """
      {
        "id": 7, "type": "sticker", "slug": "good-morning", "username": "artist", "source": "Studio",
        "file": {"md": {"webp": {"url": "https://static.klipy.com/m.webp"}}}
      }
      """
    let client = fixture(page("\(sticker),\(second)"))
    let result = try await client.items(in: .stickers, query: " \n ", page: 1, locale: "en-US")
    #expect(KlipyFixture.count == 1)
    let request = try #require(KlipyFixture.lastRequest)
    #expect(request.httpMethod == "GET")
    #expect(
      request.url?.absoluteString
        == "https://api.klipy.com/api/v1/fixture/stickers/trending?page=1&per_page=24&content_filter=high&locale=en_US"
    )
    #expect(request.value(forHTTPHeaderField: "Cookie") == nil)
    #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
    #expect(result.hasNext)
    #expect(result.items.map(\.id) == ["6914457558367152", "7"])
    let first = try #require(result.items.first)
    #expect(first.title == "Grrr Rawr")
    #expect(first.attribution == nil)
    #expect(first.stillURL?.absoluteString == "https://static.klipy.com/s.png")
    #expect(first.previewURL?.absoluteString == "https://static1.klipy.com/s.gif")
    #expect(first.previewURLs(reduceMotion: false).map(\.lastPathComponent) == ["s.gif", "s.png"])
    #expect(first.previewURLs(reduceMotion: true).map(\.lastPathComponent) == ["s.png", "s.gif"])
    #expect(first.originalURL?.absoluteString == "https://static2.klipy.com/o.gif?a=1&b=x%2By")
    let last = try #require(result.items.last)
    #expect(last.title == "good morning")
    #expect(last.attribution == "artist · Studio")
    #expect(last.previewURL == last.originalURL)
    #expect(last.stillURL == nil)
    #expect(last.previewURLs(reduceMotion: true) == [try #require(last.previewURL)])
  }

  @Test func searchEncodesUserTextAndAppKeyWithoutExtraParameters() async throws {
    let client = fixture(page(sticker, hasNext: false), apiKey: "fixture/one?#")
    let query = "猫 C++ & café#?"
    let result = try await client.items(
      in: .stickers, query: " \(query) ", page: 3, locale: "zh-Hant")
    #expect(KlipyFixture.count == 1)
    #expect(!result.hasNext)
    let url = try #require(KlipyFixture.lastRequest?.url)
    let parts = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
    #expect(parts.percentEncodedPath == "/api/v1/fixture%2Fone%3F%23/stickers/search")
    #expect(parts.percentEncodedQuery?.contains("C%2B%2B") == true)
    #expect(
      parts.queryItems == [
        URLQueryItem(name: "page", value: "3"), URLQueryItem(name: "per_page", value: "24"),
        URLQueryItem(name: "content_filter", value: "high"), URLQueryItem(name: "q", value: query),
        URLQueryItem(name: "locale", value: "zh_TW")
      ])
  }

  @Test func gifSearchAndTrendingUseOnlyTheRequestedEndpoint() async throws {
    for (query, path) in [("", "trending"), ("wave", "search")] {
      let client = fixture(page(gifItem))
      let result = try await client.items(in: .gifs, query: query, page: 2, locale: "en-US")
      #expect(KlipyFixture.count == 1)
      let request = try #require(KlipyFixture.lastRequest)
      #expect(request.httpMethod == "GET")
      let q = query.isEmpty ? "" : "&q=wave"
      #expect(
        request.url?.absoluteString
          == "https://api.klipy.com/api/v1/fixture/gifs/\(path)?page=2&per_page=24&content_filter=high\(q)&locale=en_US"
      )
      let item = try #require(result.items.first)
      #expect(item.id == "8041071659142944")
      #expect(item.stillURL?.absoluteString == "https://static.klipy.com/s.jpg?a=1&b=x%2By")
      #expect(item.previewURL?.absoluteString == "https://static1.klipy.com/s.gif")
      #expect(item.originalURL?.absoluteString == "https://static2.klipy.com/o.gif")
    }
  }

  @Test func gifPreviewUsesTheWiderStillAndKeepsTheAnimationShape() async throws {
    let source = """
      {
        "id": 13, "type": "gif",
        "file": {
          "sm": {
            "gif": {"url": "https://static.klipy.com/s.gif", "width": 165, "height": 258},
            "jpg": {"url": "https://static.klipy.com/s.jpg", "width": 165, "height": 258}
          },
          "md": {"jpg": {"url": "https://static.klipy.com/m.jpg", "width": 340, "height": 532}},
          "hd": {"gif": {"url": "https://static.klipy.com/o.gif", "width": 640, "height": 1000}}
        }
      }
      """
    let smaller = source.replacingOccurrences(of: "340", with: "128")
    let client = fixture(page("\(source),\(smaller)"))
    let result = try await client.items(in: .gifs, query: "cat", page: 1, locale: "en")
    #expect(result.items.map { $0.stillURL?.lastPathComponent } == ["m.jpg", "s.jpg"])
    for item in result.items {
      #expect(item.aspectRatio == CGFloat(165) / 258)
      #expect(item.previewURL?.lastPathComponent == "s.gif")
      #expect(item.originalURL?.lastPathComponent == "o.gif")
    }
    #expect(KlipyFixture.count == 1)
  }

  @Test func missingPreviewDimensionsUseTheStillThenTheOriginal() async throws {
    let still = gifItem.replacingOccurrences(
      of: #""size": 8560"#, with: #""width": 160, "height": 90"#)
    let original = gifItem.replacingOccurrences(
      of: #""url": "https://static2.klipy.com/o.gif""#,
      with: #""url": "https://static2.klipy.com/o.gif", "width": 180, "height": 240"#)
    let invalid = gifItem.replacingOccurrences(
      of: #""url": "https://static1.klipy.com/s.gif""#,
      with: #""url": "https://static1.klipy.com/s.gif", "width": -1, "height": 0"#)
    let malformed = still.replacingOccurrences(
      of: #""url": "https://static1.klipy.com/s.gif""#,
      with: #""url": "https://static1.klipy.com/s.gif", "width": "auto", "height": 90"#)
    let client = fixture(page("\(still),\(original),\(invalid),\(gifItem),\(malformed)"))
    let result = try await client.items(in: .gifs, query: "", page: 1, locale: "en")
    #expect(result.items.map(\.aspectRatio) == [CGFloat(16) / 9, 0.75, nil, nil, CGFloat(16) / 9])
    #expect(KlipyFixture.count == 1)
  }

  @Test func refusesAdsAndUnexpectedResponsesWithoutReturningPartialPages() async throws {
    let ad = sticker.replacingOccurrences(of: #""type": "sticker""#, with: #""type": "ad""#)
    for catalog in KlipyCatalog.allCases {
      let valid = catalog == .gifs ? gifItem : sticker
      let wrong = catalog == .gifs ? sticker : gifItem
      let unsafe = valid.replacingOccurrences(of: "static2.klipy.com", with: "example.invalid")
      for body in [
        page("\(valid),\(ad)"), page("\(valid),\(wrong)"), page(unsafe), #"{"result":false}"#, "{}"
      ] {
        let client = fixture(body)
        await #expect(throws: KlipyError.invalidResponse) {
          try await client.items(in: catalog, query: "cat", page: 1, locale: "de")
        }
      }
    }
  }

  @Test func oversizedResultsKeepTheirPositionsAndUseOnlySafeRenditions() async throws {
    let large = """
      {"id": 2, "type": "gif",
       "file": {"hd": {"gif": {"url": "https://static.klipy.com/big.gif", "size": 5242880}}}}
      """
    let client = fixture(page("\(large),\(gifItem)"))
    let result = try await client.items(in: .gifs, query: "", page: 1, locale: "en")
    #expect(result.items.map(\.title) == ["", "Wave"])
    let first = try #require(result.items.first)
    #expect(first.previewURLs(reduceMotion: false).isEmpty)
    #expect(first.previewURLs(reduceMotion: true).isEmpty)
    #expect(first.originalURL?.lastPathComponent == "big.gif")
    let onlyLarge = try await fixture(page(large))
      .items(in: .gifs, query: "", page: 2, locale: "en")
    #expect(onlyLarge.hasNext && onlyLarge.items == [first])
    for rejected in [
      large.replacingOccurrences(of: "static.klipy.com", with: "example.invalid"),
      large.replacingOccurrences(of: #""type": "gif""#, with: #""type": "ad""#),
      #"{"id": 2, "type": "gif", "file": {}}"#
    ] {
      let invalid = fixture(page("\(gifItem),\(rejected)"))
      await #expect(throws: KlipyError.invalidResponse) {
        try await invalid.items(in: .gifs, query: "", page: 1, locale: "en")
      }
    }
  }

  @Test func unavailableMediaRetainsItsLabelAndCannotTriggerADownload() async throws {
    let enormous = """
      {"id": 9, "type": "gif", "title": "Huge",
       "file": {"hd": {"gif": {"url": "https://static.klipy.com/huge.gif", "size": 20000000}}}}
      """
    try await withSettings { settings, _ in
      settings.onlineMediaAccess = .allowed
      let model = OnlineMediaSearch(
        client: fixture(page("\(enormous),\(gifItem)")), settings: settings
      ) { _, _, _ in Issue.record("Unexpected delivery") }
      model.open(locale: "en", query: "wave")
      try await waitUntil { model.phase == .loaded }
      #expect(model.items.map(\.id) == ["9", "8041071659142944"])
      #expect(model.items.first?.originalURL == nil)
      #expect(model.label(at: 0).contains(localized("Couldn’t load this image")))
      #expect(!model.requestMenu())
      #expect(model.select(0, action: .copy))
      #expect(model.downloadFailed && model.downloading == nil)
      #expect(KlipyFixture.count == 1)
      #expect(model.move(.down) && model.move(.right))
      #expect(model.selection == 1)
      #expect(model.requestMenu() && model.menuIndex == 1)
    }
  }

  @Test func emptyPageStopsPagination() async throws {
    let client = fixture(page(""))
    let result = try await client.items(in: .stickers, query: "cat", page: 1, locale: "it")
    #expect(result == KlipyPage(items: [], hasNext: false))
  }

  @Test func staticStickerUsesTheSmallPreviewAndKeepsTheOriginal() async throws {
    let client = fixture(
      page(
        """
        {
          "id": 5, "type": "sticker", "title": "Good morning",
          "file": {
            "sm": {"png": {"url": "https://static.klipy.com/s.png"}},
            "hd": {"png": {"url": "https://static.klipy.com/o.png"}}
          }
        }
        """))
    let result = try await client.items(in: .stickers, query: "", page: 1, locale: "en")
    let item = try #require(result.items.first)
    #expect(item.previewURL == item.stillURL)
    #expect(item.previewURLs(reduceMotion: false) == [try #require(item.previewURL)])
    #expect(item.previewURL?.lastPathComponent == "s.png")
    #expect(item.originalURL?.lastPathComponent == "o.png")
  }

  @Test func selectsWebPWhenTheFullGIFExceedsTheDownloadLimit() async throws {
    let client = fixture(page(sticker.replacingOccurrences(of: "93112", with: "20000000")))
    let result = try await client.items(in: .stickers, query: "", page: 1, locale: "en")
    let item = try #require(result.items.first)
    #expect(item.originalURL?.absoluteString == "https://static.klipy.com/o.webp")
    #expect(item.previewURL?.absoluteString == "https://static1.klipy.com/s.gif")
  }

  @Test func autoplayChoosesABoundedPreviewWithoutChangingThePaste() async throws {
    let client = fixture(
      page(
        """
        {
          "id": 13, "type": "gif",
          "file": {
            "xs": {"gif": {"url": "https://static.klipy.com/tiny.gif", "size": 116512}},
            "sm": {"gif": {"url": "https://static.klipy.com/large.gif", "size": 4440012}},
            "hd": {"gif": {"url": "https://static.klipy.com/original.gif", "width": 1080}}
          }
        }
        """))
    let result = try await client.items(in: .gifs, query: "cat", page: 1, locale: "en")
    let item = try #require(result.items.first)
    #expect(item.previewURL?.lastPathComponent == "tiny.gif")
    #expect(item.originalURL?.lastPathComponent == "original.gif")
    let oversized = fixture(data: Data(), contentLength: 4 * 1024 * 1024 + 1)
    let preview = try #require(item.previewURL)
    await #expect(throws: KlipyError.tooLarge) { try await oversized.preview(preview) }
  }

  @Test func oversizedStillsAndOriginalsYieldToSmallerRenditions() async throws {
    let client = fixture(
      page(
        """
        {
          "id": 8, "type": "sticker",
          "file": {
            "xs": {"png": {"url": "https://static.klipy.com/small.png", "width": 96}},
            "sm": {"png": {"url": "https://static.klipy.com/huge.png", "size": 5242880}},
            "md": {"gif": {"url": "https://static.klipy.com/medium.gif", "width": 2048}},
            "hd": {"gif": {"url": "https://static.klipy.com/huge.gif", "height": 5000}}
          }
        }
        """))
    let results = try await client.items(in: .stickers, query: "wave", page: 1, locale: "en")
    let item = try #require(results.items.first)
    #expect(item.previewURL == item.stillURL)
    #expect(item.previewURL?.lastPathComponent == "small.png")
    #expect(item.originalURL?.lastPathComponent == "medium.gif")
    let oversizedThumbnail = gifItem.replacingOccurrences(
      of: #""size": 8560"#, with: #""width": 1080"#)
    let gifs = try await fixture(page(oversizedThumbnail))
      .items(in: .gifs, query: "", page: 1, locale: "en")
    #expect(gifs.items.first?.stillURL?.lastPathComponent == "o.jpg")
  }

  @Test func rejectsInvalidKeysBeforeSendingAnything() async throws {
    for key in ["", ".", "..", " test ", "key\n", "é"] {
      #expect(KlipyClient.configured(key: key) == nil)
      let client = fixture("", apiKey: key)
      await #expect(throws: KlipyError.unauthorized) {
        try await client.items(in: .stickers, query: "", page: 1, locale: "en")
      }
      #expect(KlipyFixture.lastRequest == nil)
    }
  }

  @Test func reportsRateLimitsAndUnavailableService() async throws {
    for (status, error) in [
      (429, KlipyError.rateLimited), (401, .unauthorized), (403, .unauthorized),
      (307, .unavailable), (503, .unavailable)
    ] {
      let client = fixture("", status: status)
      await #expect(throws: error) {
        try await client.items(in: .stickers, query: "", page: 1, locale: "en")
      }
    }
  }

  @Test func transportErrorsDoNotExposeTheRequestURL() async throws {
    let client = fixture(failure: .notConnectedToInternet)
    do {
      _ = try await client.items(in: .stickers, query: "private query", page: 1, locale: "de")
      Issue.record("Expected an offline error")
    } catch let error as URLError {
      #expect(error.code == .notConnectedToInternet)
      #expect(error.failingURL == nil)
    }
  }

  @Test func onlyFetchesHTTPSFromApprovedMediaHosts() async throws {
    for address in [
      "http://static.klipy.com", "https://static.klipy.com.example.invalid",
      "https://api.klipy.com", "https://user@static.klipy.com", "https://static.klipy.com:8443"
    ] {
      let client = fixture("")
      let url = try #require(URL(string: address))
      await #expect(throws: KlipyError.invalidResponse) { try await client.media(url) }
      #expect(KlipyFixture.lastRequest == nil)
    }
  }

  @Test func sendsUnmodifiedMediaURLAndReturnsUnmodifiedImageData() async throws {
    let url = try #require(URL(string: "https://static1.klipy.com/cat?a=1&b=x%2By"))
    for (type, image) in [
      (UTType.gif, "R0lGODlhAQABAIAAAAAAAP///ywAAAAAAQABAAACAUwAOw=="),
      (.webP, "UklGRhoAAABXRUJQVlA4TA0AAAAvAAAAEAcQERGIiP4HAA=="),
      (
        .png,
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVQIW2P4//8/AwAI/AL+KDvdeAAAAABJRU5ErkJggg=="
      )
    ] {
      let bytes = try #require(Data(base64Encoded: image))
      let client = fixture(data: bytes)
      let media = try await client.media(url)
      #expect(media.data == bytes)
      #expect(media.typeIdentifier == type.identifier)
      let preview = try await client.preview(url)
      #expect(preview.data == bytes)
      #expect(preview.typeIdentifier == type.identifier)
      #expect(KlipyFixture.lastRequest?.url == url)
    }
  }

  @Test func expensiveAnimationsUseAStillPreviewButKeepTheOriginalBytes() async throws {
    let url = try #require(URL(string: "https://static.klipy.com/animation.gif"))
    let onePixel = try #require(
      Data(base64Encoded: "R0lGODlhAQABAIAAAAAAAP///ywAAAAAAQABAAACAUwAOw=="))
    for (count, animated) in [(2, true), (241, false)] {
      var bytes = Data(onePixel.prefix(19))
      for _ in 0..<count { bytes.append(onePixel.dropFirst(19).dropLast()) }
      bytes.append(0x3b)
      let client = fixture(data: bytes)
      let preview = try await client.preview(url)
      #expect((preview.stillFrame == nil) == animated)
      let original = try await client.media(url)
      #expect(original.data == bytes)
      #expect(original.stillFrame == nil)
    }

    let output = NSMutableData()
    let destination = try #require(
      CGImageDestinationCreateWithData(output, UTType.gif.identifier as CFString, 13, nil))
    let bitmap = try #require(
      CGContext(
        data: nil, width: 1000, height: 1000, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    for index in 0..<13 {
      bitmap.setFillColor(gray: CGFloat(index) / 13, alpha: 1)
      bitmap.fill(CGRect(x: 0, y: 0, width: 1000, height: 1000))
      CGImageDestinationAddImage(destination, try #require(bitmap.makeImage()), nil)
    }
    try #require(CGImageDestinationFinalize(destination))
    let preview = try await fixture(data: output as Data).preview(url)
    #expect(preview.stillFrame?.width == 1000)
  }

  @Test func jpegIsOnlyAcceptedForPreviews() async throws {
    let source = try #require(
      Data(base64Encoded: "R0lGODlhAQABAIAAAAAAAP///ywAAAAAAQABAAACAUwAOw=="))
    let image = try #require(NSBitmapImageRep(data: source))
    let bytes = try #require(image.representation(using: .jpeg, properties: [:]))
    let client = fixture(data: bytes)
    let url = try #require(URL(string: "https://static.klipy.com/thumbnail"))
    let preview = try await client.preview(url)
    #expect(preview.data == bytes)
    #expect(preview.typeIdentifier == UTType.jpeg.identifier)
    await #expect(throws: KlipyError.invalidResponse) { try await client.media(url) }
  }

  @Test func rejectsNonImageDataAndOversizedResponses() async throws {
    let url = try #require(URL(string: "https://static.klipy.com/cat.gif"))
    let payload = Data(count: EmojiOnlineHTTP.maximumResponseBytes + 1)
    let invalid = fixture(data: payload, contentLength: payload.count)
    await #expect(throws: KlipyError.invalidResponse) { try await invalid.media(url) }
    let tooLarge = fixture(data: Data(), contentLength: 16 * 1024 * 1024 + 1)
    await #expect(throws: KlipyError.tooLarge) { try await tooLarge.media(url) }
    let oversizedPage = fixture(data: payload)
    await #expect(throws: KlipyError.tooLarge) {
      try await oversizedPage.items(in: .stickers, query: "", page: 1, locale: "en")
    }
  }

  @Test func onlineAccessRequiresAKeyAndAnExplicitChoice() async throws {
    #expect(KlipyClient.configured(key: nil) == nil)
    #expect(KlipyClient.configured(key: " \n") == nil)
    #expect(KlipyClient.configured(key: "fixture") != nil)
    try await withSettings { settings, defaults in
      let model = OnlineMediaSearch(client: fixture(page(sticker)), settings: settings) {
        _, _, _ in Issue.record("Unexpected delivery")
      }
      #expect(settings.onlineMediaAccess == .ask)
      #expect(settings.showOnlineMedia && model.available)
      model.open(.stickers, locale: "uk-UA")
      model.edit("private")
      model.load()
      #expect(!model.enabled && model.isOpen)
      #expect(model.query.isEmpty)
      #expect(model.phase == .idle)
      #expect(KlipyFixture.lastRequest == nil)
      model.enable()
      try await waitUntil { model.phase == .loaded }
      #expect(AppSettings(defaults: defaults).onlineMediaAccess == .allowed)
      let url = try #require(KlipyFixture.lastRequest?.url)
      #expect(url.path.hasSuffix("/stickers/trending"))
      #expect(url.query?.contains("locale=uk_UA") == true)
      #expect(url.query?.contains("q=") == false)
      #expect(model.selection == nil)
      model.close()
      #expect(model.items.isEmpty)
      settings.showOnlineMedia = false
      #expect(AppSettings(defaults: defaults).onlineMediaAccess == .hidden)
      model.open(.stickers, locale: "uk-UA")
      model.enable()
      #expect(!model.isOpen && !model.available)
      #expect(model.phase == .idle)
      settings.showOnlineMedia = true
      #expect(AppSettings(defaults: defaults).onlineMediaAccess == .ask)
      model.open(locale: "uk-UA")
      #expect(model.isOpen && !model.enabled && model.catalog == .gifs)
      #expect(KlipyFixture.count == 1)
    }
  }

  @Test func typedQueryWaitsForConsentAndFollowsTheActiveCatalog() async throws {
    try await withSettings { settings, _ in
      let model = OnlineMediaSearch(
        client: fixture(page(gifItem)), settings: settings, debounce: .milliseconds(50)
      ) { _, _, _ in Issue.record("Unexpected delivery") }
      model.open(locale: "en", query: "coffee")
      #expect(model.catalog == .gifs && model.query == "coffee")
      #expect(model.phase == .idle && model.items.isEmpty)
      #expect(KlipyFixture.count == 0)
      model.enable()
      try await waitUntil { model.phase == .loaded }
      #expect(model.selection == 0 && model.columns == 2)
      #expect(KlipyFixture.count == 1)
      #expect(KlipyFixture.lastRequest?.url?.path.hasSuffix("/gifs/search") == true)
      #expect(KlipyFixture.lastRequest?.url?.query?.contains("q=coffee") == true)
      #expect(model.select(0, action: .paste))
      model.edit("cat")
      #expect(model.downloading == nil)
      _ = fixture(page(sticker))
      model.open(.stickers, locale: "en", query: "coffee")
      #expect(model.items.isEmpty && model.query == "cat")
      try await waitUntil { model.phase == .loaded }
      #expect(model.catalog == .stickers && model.columns == 3)
      #expect(model.items.map(\.title) == ["Grrr Rawr"])
      #expect(KlipyFixture.lastRequest?.url?.path.hasSuffix("/stickers/search") == true)
      #expect(KlipyFixture.lastRequest?.url?.query?.contains("q=cat") == true)
      model.switchCatalog(to: .stickers)
      try await Task.sleep(for: .milliseconds(80))
      #expect(KlipyFixture.count == 1)
      model.edit("   ")
      try await waitUntil { model.phase == .loaded }
      #expect(model.trending && model.selection == nil)
      #expect(KlipyFixture.lastRequest?.url?.path.hasSuffix("/stickers/trending") == true)
      _ = fixture(page(gifItem))
      model.switchCatalog(to: .gifs)
      try await waitUntil { model.phase == .loaded }
      #expect(model.trending && model.columns == 2)
      #expect(KlipyFixture.lastRequest?.url?.path.hasSuffix("/gifs/trending") == true)
      model.close()
      #expect(model.query.isEmpty && model.items.isEmpty)
    }
  }

  @Test func selectedTextFromAnotherAppNeverBecomesAKlipySearch() async throws {
    try await withSettings { settings, _ in
      settings.onlineMediaAccess = .allowed
      let model = OnlineMediaSearch(client: fixture(page(gifItem)), settings: settings) {
        _, _, _ in Issue.record("Unexpected delivery")
      }
      model.open(locale: "en", query: "private selected text", prefilled: true)
      try await waitUntil { model.phase == .loaded }
      #expect(model.catalog == .gifs && model.query.isEmpty)
      #expect(KlipyFixture.count == 1)
      #expect(KlipyFixture.lastRequest?.url?.path.hasSuffix("/gifs/trending") == true)
      #expect(KlipyFixture.lastRequest?.url?.query?.contains("q=") == false)
    }
  }

  @Test func emptySearchResultsStayEmptyUntilTheUserClearsTheField() async throws {
    try await withSettings { settings, _ in
      settings.onlineMediaAccess = .allowed
      let model = OnlineMediaSearch(client: fixture(page("")), settings: settings) {
        _, _, _ in Issue.record("Unexpected delivery")
      }
      model.open(locale: "en", query: "missing")
      try await waitUntil { model.phase == .loaded }
      #expect(!model.trending && model.items.isEmpty && !model.hasNext)
      model.load()
      #expect(KlipyFixture.count == 1)
      #expect(KlipyFixture.lastRequest?.url?.path.hasSuffix("/gifs/search") == true)
      model.edit("")
      try await waitUntil { model.phase == .loaded }
      #expect(model.trending && KlipyFixture.count == 2)
      #expect(KlipyFixture.lastRequest?.url?.path.hasSuffix("/gifs/trending") == true)
    }
  }

  @Test func untitledResultsHaveSpokenPositionsAndKeepAttribution() async throws {
    try await withSettings { settings, _ in
      settings.onlineMediaAccess = .allowed
      let unnamed = """
        {"id": 1, "type": "gif", "slug": "---",
         "file": {"sm": {"gif": {"url": "https://static.klipy.com/wave.gif"}}}}
        """
      let model = OnlineMediaSearch(
        client: fixture(page("\(gifItem),\(unnamed)")), settings: settings
      ) {
        _, _, _ in Issue.record("Unexpected delivery")
      }
      model.open(locale: "en")
      try await waitUntil { model.phase == .loaded }
      #expect(model.label(at: 0) == "Wave")
      #expect(model.label(at: 1) == localized("GIF \(2) of \(2)"))
      let attributed = unnamed.replacingOccurrences(
        of: #""type": "gif""#, with: #""type": "sticker", "username": "Artist""#)
      _ = fixture(page(attributed))
      model.switchCatalog(to: .stickers)
      try await waitUntil { model.phase == .loaded }
      #expect(model.label(at: 0) == localized("Sticker \(1) of \(1)") + " · Artist")
    }
  }

  @Test func gifNavigationUsesTwoColumnsAndResetsBetweenCatalogs() async throws {
    try await withSettings { settings, _ in
      settings.onlineMediaAccess = .allowed
      let rows = (1...5)
        .map { id in
          gifItem.replacingOccurrences(of: "8041071659142944", with: String(id))
        }
        .joined(separator: ",")
      let model = OnlineMediaSearch(client: fixture(page(rows)), settings: settings) {
        _, _, _ in Issue.record("Unexpected delivery")
      }
      model.open(locale: "en")
      try await waitUntil { model.phase == .loaded }
      #expect(model.move(.down) && model.selection == 0)
      #expect(model.move(.right) && model.selection == 1)
      #expect(model.move(.down) && model.selection == 3)
      #expect(model.move(.down) && model.selection == 4)
      #expect(model.move(.up) && model.selection == 2)
      model.hover(3, inside: true)
      _ = fixture(page(sticker))
      model.switchCatalog(to: .stickers)
      #expect(!model.navigating && model.highlighted == nil)
      try await waitUntil { model.phase == .loaded }
      #expect(model.selection == nil && model.items.count == 1)
      model.close()
      model.open(locale: "en")
      #expect(model.catalog == .gifs)
      model.close()
    }
  }

  @Test func movingAcrossATallGIFAndBackRestoresTheStartingTile() async throws {
    try await withSettings { settings, _ in
      settings.onlineMediaAccess = .allowed
      let rows = [80, 320, 80, 160, 160].enumerated()
        .map { id, height in
          """
          {
            "id": \(id), "type": "gif",
            "file": {"sm": {"gif": {
              "url": "https://static.klipy.com/\(id).gif", "width": 160, "height": \(height)
            }}}
          }
          """
        }
        .joined(separator: ",")
      let model = OnlineMediaSearch(client: fixture(page(rows)), settings: settings) {
        _, _, _ in Issue.record("Unexpected delivery")
      }
      model.open(locale: "en")
      try await waitUntil { model.phase == .loaded }
      #expect(model.move(.down) && model.selection == 0)
      #expect(model.move(.down) && model.selection == 2)
      #expect(model.move(.down) && model.selection == 3)
      #expect(model.move(.right) && model.selection == 1)
      #expect(model.move(.right) && model.selection == 1)
      #expect(model.move(.left) && model.selection == 3)
      #expect(model.move(.right) && model.selection == 1)
      #expect(model.move(.down) && model.selection == 4)
      #expect(model.move(.up) && model.selection == 1)
      #expect(model.move(.left) && model.selection == 2)
      #expect(model.move(.up) && model.selection == 0)
      #expect(model.move(.up) && !model.navigating)
      model.close()
      #expect(model.gifLayout.columns.allSatisfy { $0.isEmpty })
    }
  }

  @Test func keyboardMenusAndBoundaryJumpsFollowVisibleMediaAndResetOnClose() async throws {
    try await withSettings { settings, _ in
      settings.onlineMediaAccess = .allowed
      let rows = (1...3)
        .map { gifItem.replacingOccurrences(of: "8041071659142944", with: String($0)) }
        .joined(separator: ",")
      let model = OnlineMediaSearch(client: fixture(page(rows)), settings: settings) {
        _, _, _ in Issue.record("Unexpected delivery")
      }
      #expect(!model.requestMenu())
      model.open(locale: "en")
      try await waitUntil { model.phase == .loaded }
      #expect(model.jumpToBoundary(last: true) == nil)
      #expect(model.requestMenu())
      #expect(model.menuIndex == 0 && model.navigating)
      model.dismissMenu()
      #expect(model.menuIndex == nil && model.selection == 0)
      model.hover(1, inside: true)
      #expect(model.requestMenu())
      #expect(model.menuIndex == 1 && model.selection == 1)
      #expect(model.jumpToBoundary(last: true)?.id == "3")
      #expect(model.menuIndex == nil && model.highlighted == 2)
      #expect(model.jumpToBoundary(last: false)?.id == "1")
      #expect(model.requestMenu())
      model.close()
      #expect(model.menuIndex == nil && !model.navigating)
      #expect(!model.requestMenu())
      #expect(KlipyFixture.count == 1)
    }
  }

  @Test func stickerEditsDebounceAndBackDiscardsPendingSearches() async throws {
    try await withSettings { settings, _ in
      settings.onlineMediaAccess = .allowed
      let model = OnlineMediaSearch(
        client: fixture(page(sticker)), settings: settings, debounce: .milliseconds(30)
      ) { _, _, _ in Issue.record("Unexpected delivery") }
      model.open(.stickers, locale: "en")
      try await waitUntil { model.phase == .loaded }
      model.edit("ca")
      model.edit("cat")
      #expect(model.items.isEmpty)
      #expect(!model.select(0, action: .paste))
      try await waitUntil { model.phase == .loaded }
      #expect(KlipyFixture.count == 2)
      #expect(KlipyFixture.lastRequest?.url?.query?.contains("q=cat") == true)
      #expect(model.selection == 0)
      model.edit("cat ")
      #expect(model.phase == .loaded)
      model.edit("cancel")
      model.close()
      try await Task.sleep(for: .milliseconds(60))
      #expect(KlipyFixture.count == 2)
      #expect(model.phase == .idle)
      #expect(model.query.isEmpty && model.items.isEmpty)
      model.open(.stickers, locale: "en")
      try await waitUntil { model.phase == .loaded }
      #expect(KlipyFixture.lastRequest?.url?.path.hasSuffix("/stickers/trending") == true)
    }
  }

  @Test func offlineSearchRequiresANewRequestToRecover() async throws {
    try await withSettings { settings, _ in
      settings.onlineMediaAccess = .allowed
      let model = OnlineMediaSearch(
        client: fixture(failure: .notConnectedToInternet), settings: settings
      ) { _, _, _ in Issue.record("Unexpected delivery") }
      model.open(.stickers, locale: "en")
      try await waitUntil { model.phase == .failed(.offline) }
      #expect(model.items.isEmpty)
      #expect(!model.select(0, action: .paste))
      _ = fixture(page(sticker))
      model.load()
      try await waitUntil { model.phase == .loaded }
      #expect(model.items.count == 1)
      #expect(KlipyFixture.lastRequest?.url?.query?.hasPrefix("page=1&") == true)
    }
  }

  @Test func paginationPreservesRepeatedIDsAndStopsAfterARepeatedPage() async throws {
    try await withSettings { settings, _ in
      settings.onlineMediaAccess = .allowed
      let second = gifItem.replacingOccurrences(of: "8041071659142944", with: "2")
      let model = OnlineMediaSearch(
        client: fixture(page("\(gifItem),\(gifItem)")), settings: settings
      ) {
        _, _, _ in Issue.record("Unexpected delivery")
      }
      model.open(locale: "en")
      try await waitUntil { model.phase == .loaded }
      let firstPage = ["8041071659142944", "8041071659142944"]
      let secondPage = ["8041071659142944", "2", "2"]
      #expect(model.items.map(\.id) == firstPage && model.hasNext)
      _ = fixture(page("\(gifItem),\(second),\(second)"))
      model.load()
      try await waitUntil { model.phase == .loaded }
      #expect(model.items.map(\.id) == firstPage + secondPage)
      #expect(model.hasNext)
      model.load()
      try await waitUntil { model.phase == .loaded }
      #expect(model.items.map(\.id) == firstPage + secondPage + secondPage)
      #expect(!model.hasNext)
      model.load()
      #expect(model.phase == .loaded && KlipyFixture.count == 2)
    }
  }

  @Test func shorterOverlappingPagesAndNewSearchesKeepLoading() async throws {
    try await withSettings { settings, _ in
      settings.onlineMediaAccess = .allowed
      let second = sticker.replacingOccurrences(of: "6914457558367152", with: "2")
      let model = OnlineMediaSearch(
        client: fixture(page("\(sticker),\(second)")), settings: settings, debounce: .zero
      ) { _, _, _ in Issue.record("Unexpected delivery") }
      model.open(.stickers, locale: "en")
      try await waitUntil { model.phase == .loaded }
      _ = fixture(page(second))
      model.load()
      try await waitUntil { model.phase == .loaded }
      #expect(model.items.map(\.id) == ["6914457558367152", "2", "2"])
      #expect(model.hasNext)
      model.edit("hello")
      try await waitUntil { model.phase == .loaded }
      #expect(model.items.map(\.id) == ["2"])
      #expect(model.hasNext)
    }
  }

  @Test func paginationBoundsRetainedResultsEvenIfTheServiceKeepsOfferingMore() async throws {
    try await withSettings { settings, _ in
      settings.onlineMediaAccess = .allowed
      let rows = (1...OnlineMediaSearch.resultLimit + 1)
        .map { gifItem.replacingOccurrences(of: "8041071659142944", with: String($0)) }
        .joined(separator: ",")
      let model = OnlineMediaSearch(client: fixture(page(rows)), settings: settings) {
        _, _, _ in Issue.record("Unexpected delivery")
      }
      model.open(locale: "en")
      try await waitUntil { model.phase == .loaded }
      #expect(model.items.count == OnlineMediaSearch.resultLimit)
      #expect(!model.hasNext)
      #expect(model.items.last?.id == String(OnlineMediaSearch.resultLimit))
    }
  }

  @Test func nextPageRetriesInPlaceAndKeepsNavigationAndOrder() async throws {
    try await withSettings { settings, _ in
      settings.onlineMediaAccess = .allowed
      let model = OnlineMediaSearch(client: fixture(page(sticker)), settings: settings) {
        _, _, _ in Issue.record("Unexpected delivery")
      }
      model.open(.stickers, locale: "en")
      try await waitUntil { model.phase == .loaded }
      #expect(!model.move(.right))
      #expect(model.move(.down))
      #expect(model.selection == 0)
      _ = fixture(status: 429)
      model.load()
      model.load()
      try await waitUntil { model.phase == .failed(.rateLimited) }
      #expect(KlipyFixture.count == 1)
      #expect(model.items.count == 1 && model.hasNext)
      let rest = (2...5)
        .map { id in
          sticker.replacingOccurrences(of: "6914457558367152", with: String(id))
        }
        .joined(separator: ",")
      _ = fixture(page(rest, hasNext: false))
      model.load()
      try await waitUntil { model.phase == .loaded }
      #expect(KlipyFixture.lastRequest?.url?.query?.contains("page=2&") == true)
      #expect(model.items.map(\.id) == ["6914457558367152", "2", "3", "4", "5"])
      #expect(!model.hasNext)
      #expect(model.selection == 0)
      model.hover(3, inside: true)
      #expect(model.highlighted == 3)
      model.hover(2, inside: true)
      model.hover(3, inside: false)
      #expect(model.highlighted == 2)
      #expect(model.move(.right) && model.selection == 1)
      #expect(model.highlighted == 1)
      #expect(model.move(.down) && model.selection == 4)
      #expect(model.move(.down) && model.selection == 4)
      #expect(model.move(.left) && model.selection == 3)
      #expect(model.move(.up) && model.selection == 0)
      #expect(model.move(.up) && model.selection == nil)
      #expect(!model.navigating)
      model.load()
      #expect(model.phase == .loaded)
    }
  }

  @Test func pendingMediaCopyRequiresConsentEvenAfterThePickerCloses() async throws {
    let url = try #require(URL(string: "https://static.klipy.com/animation.gif"))
    let image = try #require(
      Data(base64Encoded: "R0lGODlhAQABAIAAAAAAAP///ywAAAAAAQABAAACAUwAOw=="))
    let media = try await fixture(data: image).media(url)
    let pending = TextPasteController.PendingCopy.online(.init(media: media), nil)
    try await withSettings { settings, defaults in
      let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
        UUID().uuidString)
      defer { try? FileManager.default.removeItem(at: directory) }
      let library = EmojiUsageStore(defaults: defaults, libraryDirectory: directory)
      settings.onlineMediaAccess = .allowed
      #expect(pending.isAvailable(settings: settings, library: library))
      settings.showOnlineMedia = false
      #expect(!pending.isAvailable(settings: settings, library: library))
      settings.showOnlineMedia = true
      #expect(!pending.isAvailable(settings: settings, library: library))
      let local = TextPasteController.PendingCopy.local(EmojiSelection(emoji: "🐈"), nil)
      #expect(local.isAvailable(settings: settings, library: library))
    }
  }

  @Test func onlineDeliveryPreservesOriginalBytesAndClipboardOwnership() async throws {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    var dependencies = TextPasteController.Session.Dependencies.live
    dependencies.pasteboard = board
    let session = TextPasteController.Session(dependencies: dependencies)
    let bytes = try #require(
      Data(base64Encoded: "R0lGODlhAQABAIAAAAAAAP///ywAAAAAAQABAAACAUwAOw=="))
    try await withSettings { settings, _ in
      var deliveries = 0
      settings.onlineMediaAccess = .allowed
      let model = OnlineMediaSearch(
        client: fixture(page(sticker)), settings: settings, session: session
      ) { image, request, action in
        deliveries += 1
        #expect(action == .copy)
        #expect(session.copy(.init(media: image), request: request))
      }
      model.open(.stickers, locale: "en")
      try await waitUntil { model.phase == .loaded }
      _ = fixture(data: Data())
      #expect(model.select(0, action: .paste))
      try await waitUntil { model.downloadFailed }
      #expect(deliveries == 0)
      _ = fixture(data: bytes)
      #expect(model.select(0, action: .copy))
      #expect(!model.select(0, action: .paste))
      board.clearContents()
      board.setString("new owner", forType: .string)
      try await waitUntil { model.downloading == nil }
      #expect(deliveries == 0)
      #expect(board.string(forType: .string) == "new owner")
      #expect(model.select(0, action: .copy))
      try await waitUntil { model.downloading == nil }
      #expect(!model.downloadFailed)
      #expect(deliveries == 1)
      #expect(KlipyFixture.lastRequest?.url == model.items.first?.originalURL)
      let gif = NSPasteboard.PasteboardType(UTType.gif.identifier)
      #expect(board.pasteboardItems?.first?.types == [gif])
      #expect(board.data(forType: gif) == bytes)
      #expect(model.select(0, action: .paste))
      model.edit(" ")
      #expect(model.downloading == nil)
      #expect(model.phase == .loaded)
      #expect(model.select(0, action: .paste))
      model.close()
      await Task.yield()
      #expect(deliveries == 1)
      #expect(model.downloading == nil)
    }
  }

  private func withSettings(_ body: (AppSettings, UserDefaults) async throws -> Void) async throws {
    let suite = "OnlineMediaSearchTests." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    try await body(AppSettings(defaults: defaults), defaults)
  }

  private func waitUntil(_ condition: () -> Bool) async throws {
    let deadline = ContinuousClock.now + .seconds(3)
    while !condition() {
      guard ContinuousClock.now < deadline else { throw URLError(.timedOut) }
      try await Task.sleep(for: .milliseconds(2))
    }
  }

  private func page(_ items: String, hasNext: Bool = true) -> String {
    #"{"result":true,"data":{"data":[\#(items)],"has_next":\#(hasNext)}}"#
  }

  private func fixture(
    _ text: String = "", data: Data? = nil, status: Int = 200, contentLength: Int? = nil,
    apiKey: String = "fixture", failure: URLError.Code? = nil
  ) -> KlipyClient {
    KlipyFixture.state.withLock {
      $0 = KlipyFixture.State(
        data: data ?? Data(text.utf8), status: status, contentLength: contentLength,
        failure: failure)
    }
    return KlipyClient(apiKey: apiKey) {
      let configuration = URLSessionConfiguration.ephemeral
      configuration.protocolClasses = [KlipyFixture.self]
      return configuration
    }
  }
}

nonisolated private final class KlipyFixture: URLProtocol, @unchecked Sendable {
  struct State: Sendable {
    let data: Data
    let status: Int
    let contentLength: Int?
    var failure: URLError.Code?
    var request: URLRequest?
    var count = 0
  }

  static let state = Mutex(State(data: Data(), status: 200, contentLength: nil))
  static var lastRequest: URLRequest? { state.withLock { $0.request } }
  static var count: Int { state.withLock { $0.count } }

  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

  override func startLoading() {
    let fixture = Self.state.withLock {
      $0.request = request
      $0.count += 1
      return $0
    }
    guard let url = request.url,
      let response = HTTPURLResponse(
        url: url, statusCode: fixture.status, httpVersion: nil,
        headerFields: fixture.contentLength.map { ["Content-Length": String($0)] })
    else { return }
    if let failure = fixture.failure {
      let error = URLError(failure, userInfo: [NSURLErrorFailingURLErrorKey: url])
      client?.urlProtocol(self, didFailWithError: error)
      return
    }
    client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
    client?.urlProtocol(self, didLoad: fixture.data)
    client?.urlProtocolDidFinishLoading(self)
  }

  override func stopLoading() {}
}
