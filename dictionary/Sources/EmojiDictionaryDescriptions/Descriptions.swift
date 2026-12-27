import EmojiDictionary
import Foundation

extension EmojiDictionary {
  public func loadDescriptions() throws -> EmojiDescriptions {
    try EmojiDescriptions(self, bundle: .module)
  }
}
