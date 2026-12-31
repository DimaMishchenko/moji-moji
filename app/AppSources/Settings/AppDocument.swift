import DesignSystem
import EmojiDictionary
import SwiftUI

enum AppDocument: CaseIterable {
  case help, privacy, terms, acknowledgements

  var title: String {
    switch self {
    case .help: localized("Moji Moji Help")
    case .privacy: localized("Privacy Policy")
    case .terms: localized("Terms of Use")
    case .acknowledgements: localized("Acknowledgements")
    }
  }

  private var url: URL? {
    switch self {
    case .help: Bundle.main.url(forResource: "Help", withExtension: "md")
    case .privacy: Bundle.main.url(forResource: "PrivacyPolicy", withExtension: "md")
    case .terms: Bundle.main.url(forResource: "TermsOfUse", withExtension: "md")
    case .acknowledgements: EmojiDictionary.noticesURL
    }
  }

  func paragraphs() throws -> [AttributedString] {
    guard let url else { throw CocoaError(.fileNoSuchFile) }
    let text = try String(contentsOf: url, encoding: .utf8)
    if self == .acknowledgements {
      var notices = [AttributedString(text)]
      for name in ["Sentry", "Sparkle"] {
        guard let license = Bundle.main.url(forResource: name + "-LICENSE", withExtension: "txt")
        else { throw CocoaError(.fileNoSuchFile) }
        notices.append(
          AttributedString(name + "\n\n" + (try String(contentsOf: license, encoding: .utf8))))
      }
      return notices
    }
    return try text.split(separator: "\n\n")
      .map { paragraph in
        try AttributedString(
          markdown: String(paragraph).trimmingCharacters(in: .whitespacesAndNewlines),
          options: .init(interpretedSyntax: .inlineOnly))
      }
  }
}

struct AppDocumentButton: View {
  let document: AppDocument
  var systemImage: String?
  @State private var presented = false

  var body: some View {
    Button {
      presented = true
    } label: {
      if let systemImage {
        Label(document.title, systemImage: systemImage)
      } else {
        Text(document.title)
      }
    }
    .keyboardActivatable { presented = true }
    .sheet(isPresented: $presented) {
      VStack(spacing: 0) {
        HStack {
          Text(document.title).font(.ds.title3.bold())
          Spacer()
          Button("Done") { presented = false }
            .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, .ds.spacing.xl)
        .padding(.vertical, .ds.spacing.md)
        Divider()
        AppDocumentView(document: document)
      }
      .frame(width: 520, height: 480)
      .onExitCommand { presented = false }
      .appLanguage()
    }
  }
}

struct AppDocumentView: View {
  let document: AppDocument
  private let paragraphs: [AttributedString]
  @Environment(\.openURL) private var openURL

  init(document: AppDocument) {
    self.document = document
    paragraphs = (try? document.paragraphs()) ?? []
  }

  var body: some View {
    ScrollView {
      if paragraphs.isEmpty {
        ContentUnavailableView(document.title, systemImage: "doc.badge.ellipsis")
      } else {
        VStack(alignment: .leading, spacing: .ds.spacing.md) {
          ForEach(paragraphs.indices, id: \.self) { index in
            let paragraph = paragraphs[index]
            if let url = paragraph.link {
              Link(destination: url) { Text(verbatim: String(paragraph.characters)) }
                .keyboardActivatable { openURL(url) }
            } else if paragraph.inlinePresentationIntent == .stronglyEmphasized {
              Text(paragraph).accessibilityAddTraits(.isHeader)
            } else {
              Text(paragraph).textSelection(.enabled)
            }
          }
        }
        .font(.ds.body)
        .lineSpacing(3)
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.ds.spacing.xl)
        .environment(\.layoutDirection, .leftToRight)
      }
    }
  }
}
