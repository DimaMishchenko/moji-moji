import { hanForm, spelling } from "./language.mjs"

const before = {
  ar: ["مو|مش|وليس|وليسوا|ليس|لا|بدون|بلا|من غير|بدل", "بل|لكن|عايز|اريد"],
  cs: ["ne|bez|[žz][áa]dn[ýáéíyaeou]+|m[íi]sto", "ale|n[ýy]br[žz]|rad[ěe]ji|sp[íi][šs]"],
  de: ["nicht|kein(?:e|en|em|er|es)?|ohne|statt|anstatt", "sondern|aber|lieber"],
  en: ["not|without|instead of|rather than|no", "but|rather|instead|just|i want|give me"],
  es: ["no|sin|nada de|en vez de|en lugar de", "sino|pero|mejor|quiero"],
  fil: ["hindi|di|huwag|wag|walang|ayoko ng|imbes na", "kundi|pero|gusto ko"],
  fr: ["pas|sans|plut[oô]t que|au lieu de", "mais|plut[oô]t|je veux"],
  id: ["bukan|jangan|tanpa|bukannya|bkn|gak mau", "tapi|melainkan|mau|aku mau"],
  it: ["non|senza|niente|invece di|anzich[eé]", "ma|bens[iì]|piuttosto|voglio"],
  nl: ["niet|geen|zonder|in plaats van", "maar|liever|wel"],
  pl: ["nie|bez|zamiast", "ale|tylko|lecz|a"],
  pt: ["n[aã]o|sem|em vez de|ao inv[eé]s de", "mas|e sim|sim|quero"],
  ru: ["не|без|вместо", "а|но|лучше|хочу|нужна|нужен"],
  uk: ["не|без|замість", "а|але|краще|хочу|треба"],
  vi: ["kh[oô]ng ph[aả]i|kh[oô]ng l[aấ]y|đừng l[aấ]y|đừng dùng|kh[oô]ng|đừng|ko", "m[aà] l[aà]|m[aà]|ch[uứ]|l[aấ]y"],
  zh: ["不要用|不要|不是|不用|别用|别给|不带|没有", "而是|换成|我要|要|给我"],
  th: ["ไม่เอา|ไม่ใช่|ไม่ต้องมี|ไม่มี|อย่าเอา", "แต่เอา|แต่เป็น|เอา|ขอ"]
}

const after = {
  bn: ["না|নয়|নয়|বাদে|ছাড়া|ছাড়া", "চাই|দাও|দিন"],
  hi: ["नहीं|नही|नहि|मत|nahi|nahin", "चाहिए|दो|भेजो|चाहिये|chahiye"],
  ja: ["じゃなくて|じゃなく|ではなくて|ではなく|よりも|以外の|なしで", "がほしい|がいい"],
  ko: ["말고|빼고|아니고|대신|보다는|말구", "줘|주세요"],
  tr: ["de[gğ]il de|de[gğ]il|yerine|olmas[ıi]n|istemiyorum", "istiyorum|olsun|laz[ıi]m"]
}

const patterns = new Map()
for (const [locale, [negative, pivot]] of Object.entries({ ...before, ...after })) {
  const compact = ["ja", "zh", "th", "ko"].includes(locale)
  const pattern = choices => new RegExp(compact ? choices : "(?:^| )(?:" + choices + ")(?= |$)", "u")
  patterns.set(locale, { negative: pattern(negative), pivot: pattern(pivot), suffix: locale in after })
}

function splitAt(text, marker) {
  const match = marker.exec(text)
  if (match) return [text.slice(0, match.index).trim(), text.slice(match.index + match[0].length).trim()]
}

const separator = / , /u
const trim = value => value.replace(/^[, ]+|[, ]+$/g, "")

function suffixContrast(left, right, pivot) {
  if (trim(right)) return [trim(right), trim(left)]
  return splitAt(left, separator) ?? splitAt(left, pivot)
}

function prefixContrast(left, right, pivot) {
  const pair = splitAt(right, separator) ?? splitAt(right, pivot)
  if (pair && !left.includes(",")) {
    const [exclude, include] = pair
    const connector = splitAt(include, pivot)
    return [connector?.[0] === "" ? connector[1] : include, exclude]
  }
  const connector = splitAt(trim(left), pivot)
  const wanted = connector?.[1] === "" ? connector[0] : left
  if (wanted.includes(",") && !wanted.endsWith(",")) return
  return [trim(wanted).replaceAll(" , ", " "), trim(right)]
}

export function contrast(dictionary, input, written) {
  const rule = patterns.get(dictionary.locale)
  if (!rule || written.length > 160 || !rule.negative.test(written)) return
  const parts = input.split(/[,;،，、；—–]+/u)
  const explicit = parts.length > 1
  const source = explicit
    ? parts.map(part => hanForm(spelling(part), dictionary.pack.han)).filter(Boolean).join(" , ")
    : written
  const split = splitAt(source, rule.negative)
  if (!split) return
  const parse = rule.suffix ? suffixContrast : prefixContrast
  const result = parse(split[0], split[1], rule.pivot)
  if (!result) return
  const [include, exclude] = result
  if (!exclude || rule.negative.test(include)) return
  return { include, exclude, explicit }
}
