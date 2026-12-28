import AppKit

@objc protocol CharacterPickerSearch {
  @objc(emojiTokensForSearchString:inLanguages:maxResults:usingBlock:)
  func tokens(
    for query: String, in languages: [String], limit: UInt,
    completion: @escaping ([NSObject]?) -> Void
  )
}

struct Page: Decodable {
  struct Example: Decodable {
    let query: String
    let apple: [String]
  }

  let examples: [Example]
}

struct ReviewError: Error, CustomStringConvertible {
  let description: String
  init(_ message: String) { description = message }
}

let cat = [
  "ar": "قطة", "bn": "বিড়াল", "cs": "kočka", "de": "Katze", "en": "cat", "es": "gato",
  "fil": "pusa", "fr": "chat", "hi": "बिल्ली", "id": "kucing", "it": "gatto", "ja": "猫",
  "ko": "고양이", "nl": "kat", "pl": "kot", "pt": "gato", "ru": "кошка", "th": "แมว",
  "tr": "kedi", "uk": "кіт", "vi": "mèo", "zh-Hans": "猫", "zh-Hant": "貓"
]

func verify() throws {
  let framework = Bundle(path: "/System/Library/PrivateFrameworks/CharacterPicker.framework")
  guard framework?.load() == true, let source = NSClassFromString("CPKDefaultDataSource"),
    let lookup = (source as AnyObject).tokens
  else { throw ReviewError("Apple’s emoji search is unavailable on this Mac.") }

  func search(_ query: String, in language: String) throws -> [String] {
    var response: [NSObject]?
    lookup(query, [language], 100) { response = $0 }
    let deadline = Date().addingTimeInterval(3)
    while response == nil && Date() < deadline {
      RunLoop.main.run(until: Date().addingTimeInterval(0.005))
    }
    guard let response else { throw ReviewError("No response for \(language) “\(query)”") }
    return try response.map { token in
      guard token.value(forKey: "localeIdentifier") as? String == language,
        let glyph = token.value(forKey: "string") as? String, !glyph.isEmpty
      else { throw ReviewError("Unexpected token or language for \(language) “\(query)”") }
      return glyph
    }
  }

  let directory = URL(fileURLWithPath: "locales", isDirectory: true)
  let files = try FileManager.default
    .contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
    .filter { $0.pathExtension == "json" }.sorted { $0.path < $1.path }
  guard Set(files.map { $0.deletingPathExtension().lastPathComponent }) == Set(cat.keys) else {
    throw ReviewError("Every site language needs a matching Apple control query.")
  }
  var changed = false
  for file in files {
    let language = file.deletingPathExtension().lastPathComponent
    guard let control = cat[language], try search(control, in: language).contains("🐱") else {
      throw ReviewError("Apple’s control search failed for \(language).")
    }
    let page = try JSONDecoder().decode(Page.self, from: Data(contentsOf: file))
    guard page.examples.count == 5 else { throw ReviewError("Expected five \(language) queries.") }
    for example in page.examples {
      let matches = try search(example.query, in: language)
      let same = matches == example.apple
      print(same ? "OK" : "Changed", language, example.query, matches)
      changed = changed || !same
    }
  }
  if changed { throw ReviewError("Apple results changed. Review the examples before publishing.") }
}

do {
  print(ProcessInfo.processInfo.operatingSystemVersionString)
  try verify()
} catch {
  print(error)
  exit(1)
}
