import Foundation

struct Contrast {
  let include: String
  let exclude: String
  let explicit: Bool
}

private struct ContrastRule: Sendable {
  let negative: NSRegularExpression
  let pivot: NSRegularExpression
  let suffix: Bool

  init(_ negative: String, _ pivot: String, compact: Bool = false, suffix: Bool = false) {
    func marker(_ choices: String) -> NSRegularExpression {
      regex(compact ? choices : "(?:^| )(?:" + choices + ")(?= |$)")
    }
    self.negative = marker(negative)
    self.pivot = marker(pivot)
    self.suffix = suffix
  }
}

private let contrastRules: [String: ContrastRule] = [
  "ar": ContrastRule("مو|مش|وليس|وليسوا|ليس|لا|بدون|بلا|من غير|بدل", "بل|لكن|عايز|اريد"),
  "bn": ContrastRule("না|নয়|নয়|বাদে|ছাড়া|ছাড়া", "চাই|দাও|দিন", suffix: true),
  "cs": ContrastRule(
    "ne|bez|[žz][áa]dn[ýáéíyaeou]+|m[íi]sto", "ale|n[ýy]br[žz]|rad[ěe]ji|sp[íi][šs]"),
  "de": ContrastRule("nicht|kein(?:e|en|em|er|es)?|ohne|statt|anstatt", "sondern|aber|lieber"),
  "en": ContrastRule(
    "not|without|instead of|rather than|no", "but|rather|instead|just|i want|give me"),
  "es": ContrastRule("no|sin|nada de|en vez de|en lugar de", "sino|pero|mejor|quiero"),
  "fil": ContrastRule("hindi|di|huwag|wag|walang|ayoko ng|imbes na", "kundi|pero|gusto ko"),
  "fr": ContrastRule("pas|sans|plut[oô]t que|au lieu de", "mais|plut[oô]t|je veux"),
  "hi": ContrastRule("नहीं|नही|नहि|मत|nahi|nahin", "चाहिए|दो|भेजो|चाहिये|chahiye", suffix: true),
  "id": ContrastRule("bukan|jangan|tanpa|bukannya|bkn|gak mau", "tapi|melainkan|mau|aku mau"),
  "it": ContrastRule("non|senza|niente|invece di|anzich[eé]", "ma|bens[iì]|piuttosto|voglio"),
  "ja": ContrastRule(
    "じゃなくて|じゃなく|ではなくて|ではなく|よりも|以外の|なしで", "がほしい|がいい", compact: true, suffix: true
  ),
  "ko": ContrastRule("말고|빼고|아니고|대신|보다는|말구", "줘|주세요", compact: true, suffix: true),
  "nl": ContrastRule("niet|geen|zonder|in plaats van", "maar|liever|wel"),
  "pl": ContrastRule("nie|bez|zamiast", "ale|tylko|lecz|a"),
  "pt": ContrastRule("n[aã]o|sem|em vez de|ao inv[eé]s de", "mas|e sim|sim|quero"),
  "ru": ContrastRule("не|без|вместо", "а|но|лучше|хочу|нужна|нужен"),
  "th": ContrastRule("ไม่เอา|ไม่ใช่|ไม่ต้องมี|ไม่มี|อย่าเอา", "แต่เอา|แต่เป็น|เอา|ขอ", compact: true),
  "tr": ContrastRule(
    "de[gğ]il de|de[gğ]il|yerine|olmas[ıi]n|istemiyorum", "istiyorum|olsun|laz[ıi]m", suffix: true
  ),
  "uk": ContrastRule("не|без|замість", "а|але|краще|хочу|треба"),
  "vi": ContrastRule(
    "kh[oô]ng ph[aả]i|kh[oô]ng l[aấ]y|đừng l[aấ]y|đừng dùng|kh[oô]ng|đừng|ko",
    "m[aà] l[aà]|m[aà]|ch[uứ]|l[aấ]y"
  ),
  "zh": ContrastRule("不要用|不要|不是|不用|别用|别给|不带|没有", "而是|换成|我要|要|给我", compact: true)
]

private let punctuation = CharacterSet(charactersIn: ",;،，、；—–")
private let separator = regex(" , ")
private let edges = CharacterSet(charactersIn: ", ")

private func splitAt(_ text: String, _ marker: NSRegularExpression) -> (String, String)? {
  guard let match = marker.firstMatch(in: text, range: text.fullRange) else { return nil }
  let source = text as NSString
  return (
    source.substring(to: match.range.location).trimmingCharacters(in: .whitespaces),
    source.substring(from: NSMaxRange(match.range)).trimmingCharacters(in: .whitespaces)
  )
}

private func suffixContrast(
  _ left: String, _ right: String, _ pivot: NSRegularExpression
)
  -> (String, String)?
{
  let include = right.trimmingCharacters(in: edges)
  if !include.isEmpty { return (include, left.trimmingCharacters(in: edges)) }
  return splitAt(left, separator) ?? splitAt(left, pivot)
}

private func prefixContrast(
  _ left: String, _ right: String, _ pivot: NSRegularExpression
)
  -> (String, String)?
{
  if !left.contains(","),
    let (exclude, include) = splitAt(right, separator) ?? splitAt(right, pivot)
  {
    if let (before, after) = splitAt(include, pivot), before.isEmpty { return (after, exclude) }
    return (include, exclude)
  }
  var wanted = left
  if let (before, after) = splitAt(left.trimmingCharacters(in: edges), pivot), after.isEmpty {
    wanted = before
  }
  if wanted.contains(",") && !wanted.hasSuffix(",") { return nil }
  let include = wanted.trimmingCharacters(in: edges).replacingOccurrences(of: " , ", with: " ")
  return (include, right.trimmingCharacters(in: edges))
}

func contrast(_ dictionary: SearchIndex, _ input: String, _ written: String) -> Contrast? {
  guard let rule = contrastRules[dictionary.locale], written.utf16.count <= 160,
    rule.negative.matches(written)
  else { return nil }
  let parts = input.components(separatedBy: punctuation)
  let explicit = parts.count > 1
  let source =
    explicit
    ? parts.map { hanForm(spelling($0), dictionary.pack.han) }
      .filter { !$0.isEmpty }
      .joined(separator: " , ")
    : written
  guard let (left, right) = splitAt(source, rule.negative) else { return nil }
  let parse = rule.suffix ? suffixContrast : prefixContrast
  guard let (include, exclude) = parse(left, right, rule.pivot), !exclude.isEmpty,
    !rule.negative.matches(include)
  else { return nil }
  return Contrast(include: include, exclude: exclude, explicit: explicit)
}
