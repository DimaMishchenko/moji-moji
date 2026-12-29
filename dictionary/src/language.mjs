export const unspaced = /[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Thai}]/u
export const continuous = /[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Hangul}\p{Script=Thai}]/u
const kana = character => String.fromCharCode(character.charCodeAt(0) - 96)

export function spelling(value) {
  return value.normalize("NFKC").toLowerCase()
    .replace(/(^|\s)(?:[a-z]\.)+[a-z]\.?(?=\s|$)/g, word => word.replaceAll(".", ""))
    .replace(/[\u200B-\u200F\uFE0E\uFE0F'’ʼ‘\x60]/g, "")
    .replace(/[ァ-ヶ]/g, kana)
    .replace(/[\u0640\u064b-\u065f\u0670]/g, "").replace(/[أإآٱ]/g, "ا").replaceAll("ى", "ي")
    .replace(/[٠-٩۰-۹]/g, c => String(c.charCodeAt(0) & 15))
    .replace(/[०-९]/g, c => String(c.charCodeAt(0) - 0x966))
    .replace(/[০-৯]/g, c => String(c.charCodeAt(0) - 0x9e6))
    .replace(/[๐-๙]/g, c => String(c.charCodeAt(0) - 0xe50))
    .replace(/[^\p{L}\p{M}\p{N}]+/gu, " ").trim()
}

export const shortcodeSyntax = /^:([a-z0-9_+-]+(?: [a-z0-9_+-]+)*)(:)?(?:(?:[🏻-🏿]{1,2})|:skin[-_]tone[-_]([2-6]):)?$/iu

export function notation(value) {
  const token = value.toLowerCase().trim()
  if (/^(?:[+#-]\d+|[\da-z]+[+#-]+|\d+[°%]|\d+[-–—/⁄]\d+|[.][a-z]+)$/u.test(token)) {
    return token.replace(/[–—]/g, "-")
  }
}

export function normalize(value) {
  return fold(spelling(value))
}

export function exactInput(value, written) {
  const raw = value.normalize("NFKC").trim()
  return /^[\p{L}\p{M}\p{N}]+(?:[- '’ʼ][\p{L}\p{M}\p{N}]+)*\+?$/u.test(raw)
    ? written + (raw.endsWith("+") ? "+" : "") : undefined
}

export function hanForm(value, table) {
  if (!table) return value
  return value.replace(/[一-鿿]/g, c => table[c] ?? c)
}

export function fold(value) {
  return value.replaceAll("ё", "е").replaceAll("ß", "ss")
    .replaceAll("œ", "oe").replaceAll("æ", "ae").replaceAll("ł", "l")
    .replaceAll("đ", "d").replaceAll("ı", "i")
    .normalize("NFD").replace(/(\p{Script=Latin})\p{M}+/gu, "$1").normalize("NFC")
}

export function unwrap(text, frames, stopAt) {
  const separator = continuous.test(text) ? "" : " "
  for (let i = 0; i < 3; i++) {
    const prefix = frames[0].find(term => text.length > term.length && text.startsWith(term + separator))
    if (prefix) text = text.slice(prefix.length).trim()
    const suffix = frames[1].find(term => text.length > term.length && text.endsWith(separator + term))
    if (suffix) text = text.slice(0, -suffix.length).trim()
    if (!prefix && !suffix || stopAt?.(text)) break
  }
  return text
}

export function phraseForms(text, rules, scope = "query") {
  if (!rules || (scope === "query" && !text.includes(" ")) || text.length > 120) return []
  const words = text.split(" ")
  if (words.length > 16) return []
  const edits = []
  for (const [start, word] of words.entries()) {
    if (!Object.hasOwn(rules, word)) continue
    for (const [position, tokens, alternatives] of rules[word]) {
      const end = start + tokens.length
      if (position === "start" && (start || scope === "suffix")) continue
      if (scope === "query" && tokens.length === words.length) continue
      if (position === "degree" && (scope !== "query" || !start || end === words.length)) continue
      if (!tokens.every((token, offset) => words[start + offset] === token)) continue
      for (const value of alternatives) edits.push({ start, end, value })
      if (edits.length >= 16) break
    }
    if (edits.length >= 16) break
  }
  const forms = new Set()
  for (const { start, end, value } of edits) {
    forms.add([...words.slice(0, start), value, ...words.slice(end)].filter(Boolean).join(" "))
    if (forms.size === 16) return [...forms]
  }
  for (const first of edits) {
    for (const second of edits) {
      if (first.end > second.start) continue
      const parts = [...words.slice(0, first.start), first.value, ...words.slice(first.end, second.start),
        second.value, ...words.slice(second.end)]
      forms.add(parts.filter(Boolean).join(" "))
      if (forms.size === 16) return [...forms]
    }
  }
  return [...forms]
}

export function variations(word, locale, { standalone = false, includeRepetitions = true } = {}) {
  const forms = new Set(numberForms(word, locale))
  const minimum = locale === "ko" ? 1 : ["ja", "bn", "hi", "ar"].includes(locale) ? 2 : 3
  const rewrite = (ending, ...options) => {
    const match = word.match(ending)
    if (!match) return
    const stem = word.slice(0, -match[0].length)
    for (const suffix of options) {
      const term = stem + suffix
      if (term.length >= minimum && term !== word) forms.add(term)
    }
  }
  if (includeRepetitions && /(.)\1\1/u.test(word)) {
    forms.add(word.replace(/(.)\1{2,}/gu, "$1$1"))
    forms.add(word.replace(/(.)\1{2,}/gu, "$1"))
  }
  if (word.length < minimum) return forms
  if (locale === "en") {
    rewrite(/ied$/, "y")
    rewrite(/ying$/, "ie")
    if (word.length >= 5) rewrite(/(?:ier|iest|ily)$/, "y")
    if (word.length > 4 && /(?:ing|ed)$/.test(word)) {
      const stem = word.replace(/(?:ing|ed)$/, "")
      if (stem.length >= 3) {
        forms.add(stem)
        forms.add(stem + "e")
        forms.add(stem + (word.endsWith("ing") ? "ed" : "ing"))
        forms.add(stem.replace(/(.)\1$/, "$1"))
      }
    }
  } else if (locale === "es") {
    rewrite(/(?:isit|it|ill|az|isim)[ao]s?$/, "o", "a", "")
    rewrite(/(?:ec|c)(?:it|ill)[ao]s?$/, "", "e", "o", "a")
    rewrite(/(?:adas?|ados?)$/, "ado", "ada", "ar")
    rewrite(/(?:idas?|idos?)$/, "ido", "ida", "ir", "er")
    rewrite(/ando$/, "ar")
    rewrite(/iendo$/, "er", "ir")
    if (word.length >= 5) rewrite(/as?$/, "o")
  } else if (locale === "pt") {
    rewrite(/(?:zinh|inh|issim)[ao]s?$/, "", "o", "a")
    rewrite(/ando$/, "ar")
    rewrite(/endo$/, "er")
    rewrite(/indo$/, "ir")
    if (word.length >= 5) rewrite(/as?$/, "o")
  } else if (locale === "fr") {
    rewrite(/euses?$/, "eux")
    rewrite(/ives?$/, "if")
    rewrite(/ees?$/, "e", "er")
    rewrite(/es?$/, "")
    rewrite(/(?:ant|ent|ez|ons)$/, "er")
    if (standalone && word.length >= 5) rewrite(/(?:is|it)$/, "ir", "ire")
  } else if (locale === "de") {
    if (/[auo]e/.test(word)) forms.add(word.replace(/([auo])e/g, "$1"))
    rewrite(/(?:en|ern|er|es|em)$/, "", "e")
    rewrite(/(?:s|n|e)$/, "")
    rewrite(/(?:chen|lein)$/, "", "e")
    rewrite(/(?:est|st|t)$/, "en")
    if (standalone) rewrite(/(?<=er|el)(?:st|t|te|ten|test|tet)$/, "n")
    rewrite(/ende[nrsm]?$/, "en")
  } else if (locale === "it") {
    rewrite(/(?:in|ett|issim)[aoie]$/, "o", "a", "e")
    rewrite(/ando$/, "are")
    rewrite(/endo$/, "ere", "ire")
  } else if (locale === "nl") {
    rewrite(/(?:en|s)$/, "")
    rewrite(/(?:etje|tje|pje|je|ie)s?$/, "")
    if (/([bcdfgklmnprst])\1en$/.test(word)) forms.add(word.slice(0, -3))
    rewrite(/zen$/, "s")
    rewrite(/ven$/, "f")
  } else if (locale === "pl") {
    rewrite(/(?:ami|ach|ow|em|ie|om|ej|ym|ych|ego)$/, "", "a", "y", "o")
    rewrite(/[aeiouy]$/, "", "a", "o", "e", "y")
    rewrite(/(?:ka|ki|ku|kiem)$/, "ek")
    if (standalone) rewrite(/czk(?:a|i|e|ami|ach)$/, "ca")
    rewrite(/ow(?:a|y|e|ie|om|ami|ach)$/, "owka")
    rewrite(/(?:cy|ce|ca)$/, "cy", "ca", "ce")
    rewrite(/(?:uje|ujesz|uja)$/, "owac")
  } else if (locale === "tr") {
    rewrite(/(?:lar|ler)(?:[iea]|im(?:iz)?(?:i|a|e|de|da|den|dan)?|in(?:iz|i|a|e)?|den|dan|de|da|iyle|iyla|le|la)?$/, "")
    rewrite(/(?:dan|den|tan|ten|yi|yu|ya|ye|im|um|nin|nun|in|un|li|lu|si|su|de|da|te|ta|yle|yla|le|la)$/, "")
    rewrite(/ci(?:k(?:lar|ler)?|g[iuea]|[kgt]en)$/, "", "k")
    rewrite(/cu(?:k(?:lar|ler)?|g[iuea])$/, "", "k")
    rewrite(/[iuea]$/, "")
    rewrite(/g[iuea]$/, "k")
    rewrite(/b[iuea]$/, "p")
    rewrite(/d[iuea]$/, "t")
  } else if (locale === "ar") {
    const stem = word.replace(/^(?:وال|بال|كال|فال|لل|ال)/, "")
    if (stem.length >= 2 && stem !== word) forms.add(stem)
    if (stem.endsWith("ه")) forms.add(stem.slice(0, -1) + "ة")
    if (stem.endsWith("ة")) forms.add(stem.slice(0, -1) + "ه")
    if (stem.length >= 4) {
      if (standalone && /^[ء-ي]{2}و[ء-ي]$/u.test(stem)) forms.add(stem.slice(0, 2) + stem.slice(3))
      if (standalone && /^م[ء-ي]ا[ء-ي]{2}$/u.test(stem)) {
        const noun = stem.slice(0, 2) + stem.slice(3)
        forms.add(noun)
        forms.add(noun + "ة")
      }
      forms.add(stem.replace(/(?:ون|ين|ات|ان|نا|ها|هم|كم|ي|ك)$/, ""))
      if (stem.endsWith("ات")) forms.add(stem.slice(0, -2) + "ة")
      if (stem.length >= 5 && /ت(?:ين|ان)$/.test(stem)) {
        forms.add(stem.slice(0, -3) + "ة")
        forms.add(stem.slice(0, -3))
      }
    }
    forms.delete(word)
  } else if (locale === "ko") {
    rewrite(/(?:에게서|에게|으로|에서|까지|처럼|하고|이랑|랑|에는|이에요|예요|입니다|이야|이다|들을|들이|들|은|는|이|가|을|를|에|로|만|와|과|도|의|요)$/, "")
    rewrite(/(?:하고|해요|했어|했어요|해|하다|한|하는)$/, "하다", "")
    rewrite(/(?:아요|어요|다|네요|지만)$/, "다", "")
  } else if (locale === "fil") {
    if (word.length >= 5) {
      const stem = word.replace(/^(?:nag|mag|pag|mga|ma|na|ipa|pang|pinag)/, "")
      if (stem !== word) forms.add(stem)
    }
    rewrite(/(?:han|an|in|hin|ng)$/, "")
  } else if (locale === "ru" || locale === "uk") {
    const russian = locale === "ru"
    if (russian) {
      rewrite(/(?:ами|ями|ах|ях|ов|ей|ом|ем|ой|ою|ью|ам|ям|ев|ею)$/, "", "а", "я", "ь", "о", "е")
      rewrite(/(?:ыми|ими|ого|его|ому|ему|ую|ая|ые|ое|ых|ым|ой)$/, "ый", "ий", "ой")
      rewrite(/(?:ую|яя|ие|ее|их|им)$/, "ий", "ый")
      rewrite(/[уыиаяею]$/, "", "а", "о", "я", "ь", "й")
      rewrite(/(?:ешь|ете|ем|ют|ет|ла|ли|л)$/, "ть")
      rewrite(/(?:ишь|ите|ит|им|ят|ут)$/, "ить")
    } else {
      rewrite(/(?:ами|ями|ьми|ах|ях|ів|ій|ом|ем|ою|ею|єю|ам|ям|еві|ові)$/, "", "а", "я", "ь", "о", "е")
      rewrite(/(?:ток|ткам|тками|тки)$/, "тка")
      if (standalone) rewrite(/ь?ц(?:і|ів|ям|ях|ями)$/, "ець")
      rewrite(/(?:ими|ого|ому|ої|ою|их|им)$/, "ий", "ій")
      rewrite(/[уіиаояею]$/, "", "а", "о", "я", "ь", "й", "ий")
      rewrite(/(?:єш|єте|ємо|ють|є|ла|ли|в)$/, "ти")
      rewrite(/(?:иш|ите|ить|имо|ять|уть)$/, "ити")
    }
    if (standalone) rewrite(/к(?:и|ам|ами|ах|ів|ов)$/, "ок")
    rewrite(/(?:очк|ечк|оньк|еньк)[ауыеіи]$/, "ок", "ка", "я", "о")
    rewrite(/(?:ик|ік)(?:а|у|ом|и|ов|ів)?$/, "", "а")
  } else if (locale === "cs") {
    rewrite(/(?:ama|ema|ami|emi|ach|ech|ich|em|ou|um)$/, "", "a", "e", "o")
    rewrite(/(?:ych|ym|eho|emu|ymi)$/, "y", "a", "e")
    rewrite(/[uyiao]$/, "", "a", "e", "o", "y")
    rewrite(/(?:ky|ku|ka|kem|ci)$/, "ek")
    rewrite(/(?:es|ete|im|is|ite)$/, "it", "et")
  } else if (locale === "id") {
    rewrite(/(?:nya|ku|mu|lah|kah|kan|an)$/, "")
    if (word.length > 5) {
      const root = word.replace(/^(?:meng|meny|men|mem|ber|per|ter|di|me)/, "")
      if (root !== word && root.length >= 3) forms.add(root)
    }
  } else if (locale === "hi") {
    rewrite(/(?:ियाँ|ियां|ियों|िया)$/u, "ी")
    rewrite(/(?:ों|ें|ओं|एँ|एं|ाँ|ां)$/u, "", "ा")
    rewrite(/े$/u, "ा")
    rewrite(/(?:ते|ती|ता|ना|ने)$/u, "ना", "ता", "ती", "")
    rewrite(/(?:वाला|वाली|वाले)$/u, "")
  } else if (locale === "bn") {
    rewrite(/(?:গুলোকে|গুলোর|গুলো|গুলি|গুলিকে|গুলির|দেরকে|দের|টার|টা|টির|টি|খানা|খানি|খান|খানার|খানির|গুলিতে|গুলোতে|টাকে|টিকে|টাই|টাও|টিতে|টায়|টায়|কে|এর|ের|রা|সহ|তে)$/u, "")
    if (word.length >= 5) rewrite(/(?:র|ে|টা|টি)$/u, "")
  } else if (locale === "ja") {
    rewrite(/(?:かった|くて|すぎる|そう)$/, "い")
    rewrite(/(?:しました|している|してる|して|したい|した|します)$/, "する", "")
    rewrite(/(?:ってる|っている|った|いたい)$/, "う", "る")
    rewrite(/(?:たい|ています|ている|てる|ました|ます)$/, "る", "")
    rewrite(/(?:さん|ちゃん|くん|君|たち)$/, "")
  }
  return forms
}

export function numberForms(word, locale) {
  if (word.length < 4) return []
  if (locale === "en" && /[^sui]s$/.test(word)) {
    const forms = [word.slice(0, -1)]
    if (word.endsWith("ies")) forms.push(word.slice(0, -3) + "y")
    if (/(?:s|x|z|ch|sh)es$/.test(word)) forms.push(word.slice(0, -2))
    return forms
  }
  if (locale === "es" && word.endsWith("s")) {
    if (word.endsWith("ces")) return [word.slice(0, -3) + "z", word.slice(0, -1)]
    if (word.endsWith("es")) return [word.slice(0, -2), word.slice(0, -1)]
    return [word.slice(0, -1)]
  }
  if (locale === "pt" && word.endsWith("s")) {
    if (/(oes|aes|aos)$/.test(word)) return [word.slice(0, -3) + "ao"]
    if (/[rz]es$/.test(word)) return [word.slice(0, -2)]
    if (word.endsWith("ais")) return [word.slice(0, -3) + "al", word.slice(0, -1)]
    return [word.slice(0, -1)]
  }
  if (locale === "it" && /[ie]$/.test(word)) {
    const stem = word.slice(0, -1)
    const forms = word.endsWith("i") ? [stem + "o", stem + "e"] : [stem + "a"]
    if (/[cg]h$/.test(stem)) forms.push(stem.slice(0, -1) + (word.endsWith("i") ? "o" : "a"))
    if (/[cg]$/.test(stem)) forms.push(stem + (word.endsWith("i") ? "io" : "ia"))
    return forms
  }
  if (locale === "fr" && /[xs]$/.test(word)) {
    if (word.endsWith("aux")) return [word.slice(0, -3) + "al", word.slice(0, -1)]
    return [word.slice(0, -1)]
  }
  return []
}

export function localeTag(input, language, parents) {
  const parsed = /^([a-z]{2,3})(?:-([a-z]{4}))?(?:-([a-z]{2}|[0-9]{3}))?(?:-[a-z0-9]{1,8})*$/i.exec(input.replaceAll("_", "-"))
  if (!parsed || parsed[1].toLowerCase() !== language) throw new RangeError("Locale does not match the language pack")
  const script = parsed[2]?.toLowerCase()
  const territory = parsed[3]?.toUpperCase()
  const traditional = language === "zh" && (script === "hant" || (!script && ["TW", "HK", "MO"].includes(territory)))
  const root = traditional ? language + "-Hant" : language
  const tag = root + "-" + territory
  return Object.hasOwn(parents, tag) ? tag : root
}

function sameSuffix(a, b, i, j) {
  while (i < a.length) if (a[i++] !== b[j++]) return false
  return true
}

export function correctionCost(a, b, title = false) {
  if (a.length > b.length) return correctionCost(b, a, title)
  if (a.length < 3 || b.length - a.length > 1) return 0
  let i = 0
  while (i < a.length && a[i] === b[i]) i++
  if (a.length !== b.length) {
    if (!sameSuffix(a, b, i, i + 1)) return 0
    if (b[i] === b[i - 1]) return 19
    return a.length >= (title ? 3 : 4) ? 29 : 0
  }
  if (i === a.length) return 0
  if (a[i] === b[i + 1] && a[i + 1] === b[i] && sameSuffix(a, b, i + 2, i + 2)) return 22
  if (!title && a.length >= 6 && i >= 1 && a.at(-1) === b.at(-1)) {
    if (a.replace(/(.)\1/g, "$1") === b.replace(/(.)\1/g, "$1")) return 36
    let end = a.length - 1
    while (end > i && a[end] === b[end]) end--
    if (end - i === 2) {
      const segment = a.slice(i, end + 1)
      const other = b.slice(i, end + 1)
      if (segment.split("").sort().join("") === other.split("").sort().join("")) return 35
    }
  }
  return a.length >= (title ? 4 : 5) && sameSuffix(a, b, i + 1, i + 1) ? 34 : 0
}
