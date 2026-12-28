import Foundation
import Testing

@testable import MojiMoji

struct AppDocumentTests {
  @Test(arguments: AppDocument.allCases)
  func documentsAreBundledWithStandaloneLinks(document: AppDocument) throws {
    let paragraphs = try document.paragraphs()
    let first = try #require(paragraphs.first)
    if document == .acknowledgements {
      let notices = String(first.characters)
      #expect(notices.contains("Apache License"))
      #expect(notices.contains("Unicode License"))
      #expect(paragraphs.contains { String($0.characters).contains("Copyright (c) 2015 Sentry") })
      #expect(paragraphs.contains { String($0.characters).contains("Andy Matuschak") })
      return
    }

    let links = paragraphs.compactMap(\.link)
    #expect(links.contains { $0.scheme == "mailto" })
    #expect(links.contains { $0.scheme == "https" })
    for paragraph in paragraphs where paragraph.runs.contains(where: { $0.link != nil }) {
      let link = try #require(paragraph.link)
      #expect(link.scheme == "mailto" || link.scheme == "https")
    }
  }
}
