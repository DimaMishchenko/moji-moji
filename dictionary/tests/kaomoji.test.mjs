import assert from "node:assert/strict"
import test from "node:test"
import { KaomojiDictionary } from "../src/kaomoji.mjs"
import { hanForm, normalize, spelling } from "../src/language.mjs"
import { posting } from "../src/retrieval.mjs"
import { languages, rows, split } from "../tools/entries.mjs"
import { loadKaomojiPack, loadPack } from "../tools/load.mjs"

const pack = loadKaomojiPack()
const en = new KaomojiDictionary(pack)
const shrug = "¯\\_(ツ)_/¯"
const flip = "(╯°□°）╯︵ ┻━┻"
const classics = [shrug, "ಠ_ಠ", "(⌐■_■)", "( ͡° ͜ʖ ͡°)", flip]
const texts = result => result.entries.map(entry => entry.text)

test("every curated face survives indexing and appears in exactly one browse group", () => {
  const catalog = en.sections.flatMap(section => texts(section))
  assert.ok(catalog.length >= 4000)
  assert.deepEqual(texts(en.sections[0]), classics)
  assert.equal(en.catalogSymbol, rows("kaomoji/sections.tsv")[0][3])
  assert.ok(classics.some(text => text.includes(en.catalogSymbol)))
  assert.ok(en.sections[0].entries.at(-1).wide)
  assert.ok(en.sections.at(-1).entries.every(face => /^[\x20-\x7e]+$/u.test(face.text)))
  assert.equal(new Set(catalog).size, catalog.length)
  assert.equal(catalog.length, en.entries.length)
  const source = rows("kaomoji/faces.tsv")
  assert.equal(source.length, catalog.length)
  for (const [i, [text, meanings, , width, , aliases]] of source.entries()) {
    const entry = en.entries[i]
    assert.equal(text, entry.text)
    assert.equal(entry.wide, width === "wide")
    assert.equal(entry.meaning, split(meanings)[0])
    assert.equal(en.lookup(text), entry)
    assert.equal(en.unscopedQuery(text), text)
    assert.equal(en.search(text).entries[0], entry)
    for (const query of [
      "kaomoji: " + text, text + " : kaomoji", "kaomoji:" + text, text + ":kaomoji",
      "kaomoji-" + text, text + "-kaomoji"
    ]) {
      assert.equal(en.unscopedQuery(query), text, query)
      assert.equal(en.search(query).entries[0], entry, query)
    }
    for (const term of split(aliases)) {
      const matches = en.search(term).entries
      assert.ok(matches.includes(entry), text + " missing for " + term)
      for (let i = term.indexOf(" "); i >= 0; i = term.indexOf(" ", i + 1)) {
        const left = term.slice(0, i)
        const right = term.slice(i + 1)
        if (!en.markers.has(normalize(left)) && !en.markers.has(normalize(right))) continue
        assert.deepEqual(en.search(right + " " + left).entries, matches, term)
      }
    }
  }
})

test("all localized labels identify their own meaning and explicit section names stay intact", () => {
  assert.deepEqual(Object.keys(pack.labels), [...languages, "zh-Hant"])
  for (const [locale, names] of Object.entries(pack.labels)) {
    const dictionary = new KaomojiDictionary(pack, locale)
    const ascii = dictionary.sections.at(-1)
    for (const [id, label] of names.entries()) {
      if (pack.keys[id].startsWith("@")) break
      const first = dictionary.search(label).entries[0]
      assert.equal(first?.meaning, pack.keys[id], locale + " " + label)
      assert.equal(first.name, label)
      for (const filter of ["kaomoji", "ASCII", dictionary.sections[0].title, ascii.title]) {
        const before = filter + " " + label
        const after = label + " " + filter
        assert.equal(dictionary.unscopedQuery(before), label, locale + " " + before)
        assert.equal(dictionary.unscopedQuery(after), label, locale + " " + after)
        assert.deepEqual(dictionary.search(before).entries, dictionary.search(after).entries, locale + " " + label)
      }
    }
    const catalog = dictionary.search(dictionary.sections[0].title)
    assert.equal(dictionary.unscopedQuery(dictionary.sections[0].title), "")
    assert.ok(catalog.isCatalog && catalog.isExplicit)
    assert.deepEqual(texts(catalog), dictionary.sections.flatMap(texts))
    const result = dictionary.search(ascii.title)
    assert.equal(dictionary.unscopedQuery(ascii.title), "")
    assert.ok(result.isExplicit && !result.isCatalog)
    assert.deepEqual(texts(result), texts(ascii))
  }
  assert.equal(new KaomojiDictionary(pack, "zh_TW").locale, "zh-Hant")
  assert.equal(new KaomojiDictionary(pack, "tl-PH").locale, "fil")
  assert.equal(new KaomojiDictionary(pack, "in-ID").locale, "id")
  assert.throws(() => new KaomojiDictionary(pack, "zz"), RangeError)
})

test("exact symbol phrases retain their catalog words", () => {
  for (const query of ["ASCII CAN", "ascii us", "ASCII ESC", "ASCII DEL", "ASCII SO", "ASCII space", "ASCII control"]) {
    assert.equal(en.unscopedQuery(query), query)
    assert.deepEqual(en.search(query).entries, [], query)
  }
  assert.equal(en.unscopedQuery("ASCII"), "")
  assert.equal(en.unscopedQuery("ASCII art"), "")
  assert.equal(en.unscopedQuery("ASCII smile"), "smile")
})

test("catalog markers leave only the original search subject", () => {
  const labels = new Set()
  for (const locale of Object.keys(pack.labels)) {
    const file = locale === "en" ? "kaomoji/sections.tsv" : `kaomoji/locales/${locale}.tsv`
    for (const [id, label, aliases] of rows(file)) {
      if (id !== "@all" && id !== "@ascii") continue
      for (const marker of [label, ...split(aliases)]) labels.add(marker)
    }
  }
  const normalized = new Set([...labels].map(normalize))
  const shared = new Set()
  for (const locale of languages) {
    const { exact, han } = loadPack(locale)
    for (const key of normalized) {
      if (posting(exact, hanForm(key, han))) shared.add(key)
    }
  }
  for (const marker of labels) {
    assert.equal(en.unscopedQuery(marker), shared.has(normalize(marker)) ? marker : "", marker)
    for (const text of ["🐶", ":)", "face palm"]) {
      for (const query of [marker + " " + text, text + " " + marker]) {
        assert.equal(en.unscopedQuery(query), text, query)
        assert.ok(en.search(query).isExplicit, query)
      }
    }
    for (const query of [marker + " ASCII", "ASCII " + marker]) {
      assert.equal(en.unscopedQuery(query), "", query)
      assert.deepEqual(en.search(query).entries, en.sections.at(-1).entries, query)
    }
  }
  for (const marker of ["ASCII", " AsCiI ", "ＡＳＣＩＩ", "ASCİİ", "ascii faces", "kaomoji", "text faces"]) {
    assert.equal(en.unscopedQuery(marker), "")
  }
  for (const [query, expected] of [
    ["ASCII dog", "dog"], ["smile ASCII", "smile"], ["ASCII :)", ":)"], ["XD kaomoji", "XD"],
    ["ASCII 🐶", "🐶"], ["顔文字😂", "😂"], ["猫颜文字", "猫"], ["kaomoji happy tears", "happy tears"],
    ["ASCII faces ( ͡° ͜ʖ ͡°)", "( ͡° ͜ʖ ͡°)"]
  ]) assert.equal(en.unscopedQuery(query), expected)
  for (const query of ["aşçı", "asci", "aşçıları", "ASCIIfoo", ":)", "XD", "happy tears", "🤷"]) {
    assert.equal(en.unscopedQuery(query), query)
  }
})

test("overlapping names, repeated markers and unusual spaces preserve the subject", () => {
  for (const phrase of ["smiley face", "face palm", "face in clouds", "face without mouth", "face with hearts"]) {
    for (const marker of ["kaomoji", "ASCII", "text faces"]) {
      for (const query of [marker + " " + phrase, phrase + " " + marker, marker + " " + phrase + " kaomoji"]) {
        assert.equal(en.unscopedQuery(query), phrase, query)
      }
    }
  }
  for (const query of ["text smiley face", "Japanese smiley face"]) assert.equal(en.unscopedQuery(query), "smiley face")
  for (const query of ["kaomoji ASCII dog", "dog ASCII kaomoji", "ASCII dog kaomoji", "ASCII\u0085dog",
    "ASCII\u200Bdog", "ASCII\uFEFFdog", "ASCİİ dog", "ASCII\u202Fdog", "kaomoji ASCII dog ASCII"]) {
    assert.equal(en.unscopedQuery(query), "dog")
    assert.deepEqual(en.search(query).entries, en.search("ASCII dog").entries, query)
  }
  for (const query of ["kaomoji ASCII :)", "ASCII :) kaomoji", ":) kaomoji ASCII"]) {
    assert.equal(en.unscopedQuery(query), ":)")
    assert.deepEqual(en.search(query).entries, en.search("ASCII :)").entries, query)
  }
  for (const query of ["カオモジ猫", "顔もじ猫", "猫文字脸", "猫文字臉"]) {
    assert.equal(en.unscopedQuery(query), "猫")
    assert.deepEqual(en.search(query).entries, en.search("猫").entries)
  }
  for (const query of ["スマイリー", "émoticône", "emoticono", "表情符號", "gumawa ng text face", "emoticones y emociones"]) {
    assert.equal(en.unscopedQuery(query), query)
    assert.ok(en.search(query).isExplicit)
  }
  assert.equal(en.unscopedQuery("ASCII faces (  ͡°   ͜ʖ  ͡°)"), "(  ͡°   ͜ʖ  ͡°)")
  assert.equal(en.unscopedQuery("caritas para copiar y pegar perro"), "perro")
})

test("catalog words inside phrases and beside punctuation stay local", () => {
  for (const [query, subject] of [
    ["kaomoji-ASCII", ""], ["ASCII-dog", "dog"], ["dog–ASCII", "dog"],
    ["ASCII-face palm", "face palm"], ["kaomoji: dog", "dog"], ["顔文字： 猫", "猫"],
    ["kaomoji: :dog:", ":dog:"], ["kaomoji :dog:", ":dog:"], ["kaomoji:D", ":D"],
    ["kaomoji: face palm", "face palm"], ["kaomoji: 😔", "😔"], ["kaomoji: ASCII", ""],
    ["kaomoji:dog", "dog"], ["顔文字：猫", "猫"], ["kaomoji.dog", "dog"], ["dog (ASCII)", "dog"],
    ["kaomoji:🐶", "🐶"], ["ASCII-🐶", "🐶"], ["kaomoji:dog:", ":dog:"], ["kaomoji::dog:", ":dog:"],
    ["世界表情符号日", "世界表情符号日"], ["kaomoji: 世界表情符號日", "世界表情符號日"],
    ["ASCII :-)", ":-)"], ["kaomoji -ㅅ-", "-ㅅ-"], ["ASCII emoticones y emociones", "emoticones y emociones"],
    ["gumawa ng text face kaomoji", "gumawa ng text face"], ["sad ASCII cat", "sad cat"],
    ["happy ascii dog", "happy dog"], ["bear emoticon face", "bear face"]
  ]) {
    assert.equal(en.unscopedQuery(query), subject, query)
    assert.ok(en.search(query).isExplicit, query)
  }
  for (const query of ["ASCIIfoo🙂", "kaomojiword🙂", "ASCIIfoo猫"]) {
    assert.equal(en.unscopedQuery(query), query)
    assert.ok(!en.search(query).isExplicit)
  }
  assert.deepEqual(en.search("ASCII-dog").entries, en.search("ASCII dog").entries)
  assert.deepEqual(en.search("ASCII-🐶").entries, en.search("ASCII 🐶").entries)
  assert.deepEqual(en.search("kaomoji:🐶").entries, en.search("kaomoji 🐶").entries)
  const { codes, entries } = loadPack("en")
  for (const { emoji } of entries) {
    assert.equal(en.unscopedQuery("kaomoji:" + emoji), emoji)
    assert.equal(en.unscopedQuery("ASCII-" + emoji), emoji)
  }
  for (const code of Object.keys(codes)) assert.equal(en.unscopedQuery("kaomoji: " + code), code)
  assert.equal(en.search("happy ascii dog").entries[0].text, "U^.^U")
  assert.equal(en.search("hug with ascii heart").entries[0].text, "(っ^_^)っ <3")
  for (const key of pack.index.keys) {
    if (!key.includes(" ")) continue
    const words = key.split(" ")
    if (words.some(word => Object.hasOwn(pack.markers, word))) assert.ok(en.search(key).isExplicit, key)
  }
})

test("overlapping indexed phrases keep their ranked matches when the filter moves", () => {
  const dictionaries = Object.keys(pack.labels).map(locale => new KaomojiDictionary(pack, locale))
  const starts = new Set()
  const ends = new Set()
  for (const marker of Object.keys(pack.markers)) {
    const words = marker.split(" ")
    for (let i = 1; i < words.length; i++) {
      starts.add(words.slice(i).join(" "))
      ends.add(words.slice(0, i).join(" "))
    }
  }
  for (const [i, phrase] of pack.index.keys.entries()) {
    if (!phrase.includes(" ") || phrase !== spelling(phrase)) continue
    const words = normalize(phrase).split(" ")
    if (words.some(word => Object.hasOwn(pack.markers, word))) continue
    const overlaps = words.some((_, j) => j > 0 &&
      (starts.has(words.slice(0, j).join(" ")) || ends.has(words.slice(j).join(" "))))
    if (!overlaps) continue
    const dictionary = dictionaries[pack.index.values[i][1]]
    if (dictionary.unscopedQuery(phrase) !== phrase) continue
    for (const filter of ["kaomoji", "ASCII"]) {
      const before = dictionary.search(filter + " " + phrase, { prefix: false })
      const after = dictionary.search(phrase + " " + filter, { prefix: false })
      assert.deepEqual(before.entries, after.entries, dictionary.locale + " " + filter + " " + phrase)
    }
  }
})

test("catalog filters preserve indexed phrases in either order", () => {
  for (const [locale, filter, phrase] of [
    ["en", "kaomoji", "face down"], ["en", "kaomoji", "face in hands"],
    ["en", "kaomoji", "face behind hands"], ["en", "kaomoji", "face with glasses"],
    ["en", "ASCII", "classic smiley"], ["de", "ASCII", "süßer Smiley"],
    ["en", "ASCII", "little halo smiley"], ["en", "ASCII", "screaming emoji"],
    ["en", "ASCII", "grumpy smiley"], ["en", "ASCII", "congratulations emoji"],
    ["en", "ASCII", "crying"], ["en", "ASCII", "sleep"], ["de", "ASCII", "cry"],
    ["en", "ASCII", "sleeping dog"], ["en", "ASCII art", "rose"], ["en", "kaomoji", "umbrella"],
    ["en", "ASCII", "angry eyes emoji"], ["en", "ASCII", "mind blown emoji"],
    ["en", "ASCII", "phew emoji"], ["en", "ASCII", "ick emoji"],
    ["cs", "ASCII", "Smajlík v tmavých brýlích"], ["nl", "ASCII", "Gezicht verbergen"],
    ["pl", "ASCII", "Radosna buźka"], ["vi", "Mặt cười ASCII", "Mèo cười"]
  ]) {
    const dict = new KaomojiDictionary(pack, locale)
    const first = filter + " " + phrase
    const last = phrase + " " + filter
    assert.equal(dict.unscopedQuery(first), phrase)
    assert.equal(dict.unscopedQuery(last), phrase)
    const expected = dict.search(last, { prefix: false }).entries
    assert.ok(expected.length, phrase)
    assert.deepEqual(dict.search(first, { prefix: false }).entries, expected, phrase)
  }
  assert.equal(en.unscopedQuery("cat smiley ASCII"), "cat smiley")
})

test("punctuation around filters preserves symbols, digits and literal faces", () => {
  for (const [query, subject] of [
    ["kaomoji ?", "?"], ["! ASCII", "!"], ["ASCII !", "!"], ["kaomoji /", "/"],
    ["kaomoji: 3", "3"], ["3 :kaomoji", "3"], ["kaomoji:3", ":3"], ["kaomoji :3", ":3"],
    ["kaomoji : 3", "3"], ["3 : kaomoji", "3"], ["kaomoji : ?", "?"], ["ASCII : !", "!"],
    ["kaomoji: :3", ":3"], ["kaomoji: ASCII", ""], ["ASCII!", ""]
  ]) {
    assert.equal(en.unscopedQuery(query), subject, query)
    assert.ok(en.search(query).isExplicit, query)
  }
  assert.deepEqual(en.search("kaomoji: 3").entries, en.search("3").entries)
  assert.equal(en.search("kaomoji :3").entries[0].text, ":3")
})

test("common names, idioms and visible fragments lead with recognizable classics", () => {
  for (const [query, expected] of [
    ["idk", shrug], ["I DON’T KNOW", shrug], ["shoulder shrug", shrug], ["shurg", shrug],
    ["look of disapproval", classics[1]], ["deal with it", classics[2]], ["lenny face", classics[3]],
    ["table flip", flip], ["flip the table", flip], ["(╯°□°)╯︵ ┻━┻", flip], ["┻━", flip],
    ["tabel flip", flip], ["table filp", flip], ["tabke flip", flip], ["classic shrug", shrug],
    ["顔文字 くま", "ʕ•ᴥ•ʔ"], ["uwu", "UwU"], ["owo", "OwO"], ["shrug kaomoji", shrug]
  ]) {
    const result = en.search(query)
    assert.equal(result.entries[0]?.text, expected, query)
    assert.equal(new Set(texts(result)).size, result.entries.length)
  }
  for (const query of ["kaomoji", "kaom", "text faces", "Japanese emoticons", "顔文字", "kaomji", "kaomiji"]) {
    assert.ok(en.search(query).isCatalog, query)
  }
  for (const query of ["ascii", "asci", "visages ASCII", "ASCII yüzleri"]) {
    assert.deepEqual(texts(en.search(query)), texts(en.sections.at(-1)))
  }
  assert.equal(en.search("ascii smile").entries[0]?.text, ":)")
  for (const query of ["text bubble", "text editor", "plain text", "old school bus", "oldschool phone"]) {
    assert.ok(!en.search(query).isExplicit, query)
  }
  assert.ok(en.search("ascii smile").entries.every(entry => /^[\x20-\x7e]+$/u.test(entry.text)))
  assert.ok(en.search("shru").entries.length)
  assert.deepEqual(en.search("shru", { prefix: false }).entries, [])
})

test("ASCII scopes constrain literal, fragment, emoji and meaning matches", () => {
  for (const marker of ["(ASCII)", "[ASCII]", "“ASCII”", "ASCII!", "ASCII art", "ASCII style faces", "Japanese ASCII art"]) {
    assert.deepEqual(en.search(marker).entries, en.sections.at(-1).entries, marker)
    for (const query of [marker + " dog", "dog " + marker]) {
      assert.equal(en.unscopedQuery(query), "dog", query)
      assert.deepEqual(en.search(query).entries, en.search("ASCII dog").entries, query)
    }
  }
  for (const query of ["ASCII smiley face", "smiley face ASCII", "text smiley face", "Japanese smiley face"]) {
    const result = en.search(query)
    assert.ok(result.isExplicit, query)
    assert.equal(result.entries[0]?.meaning, "smile", query)
  }
  for (const query of ["bear", "ʕ•ᴥ•ʔ", "table flip", "dog", "😂", "smiley face", shrug, ":(", "(:3"]) {
    const matches = en.search("ASCII " + query)
    assert.ok(matches.isExplicit && matches.entries.length, query)
    assert.ok(matches.entries.every(entry => /^[\x20-\x7e]+$/.test(entry.text)), query)
    assert.deepEqual(matches.entries, en.search(query + " ASCII").entries, query)
  }
  for (const query of ["ASCII ಠ_ಠ", "ASCII ┻━", "lenny ASCII"]) {
    const result = en.search(query)
    assert.ok(result.isExplicit, query)
    assert.deepEqual(result.entries, [], query)
  }
})

test("similar emotions, gestures and animals have distinct first choices", () => {
  for (const [query, expected] of [
    ["happy tears", "moved"], ["tears of laughter", "tears-of-laughter"],
    ["tears of rage", "angry-cry"], ["smiling through tears", "bittersweet"],
    ["teary eyes", "teary"], ["nervous laugh", "nervous-laugh"], ["overstimulated", "overwhelmed"],
    ["crying cat", "cat-sad"], ["heart eyes cat", "cat-love"], ["happy cat", "cat-happy"],
    ["shy fingers touching", "bashful"], ["sending you love", "sending-love"],
    ["too much going on", "overwhelmed"], ["smiling through the pain", "bittersweet"],
    ["have tears in my eyes", "teary"], ["let's goooo", "cheer"], ["lil penguin", "penguin"],
    ["sleepy cat", "cat-sleep"], ["眠そうな猫", "cat-sleep"], ["졸린 고양이", "cat-sleep"],
    ["put the table back", "restore"], ["double table flip", "double-flip"],
    ["eating ramen", "noodles"], ["beer", "toast"], ["👍", "thumbs-up"]
  ]) assert.equal(en.search(query).entries[0]?.meaning, expected, query)
  assert.ok(!en.search("beer").entries.some(entry => entry.meaning === "bear"))
  assert.equal(new KaomojiDictionary(pack, "nl").search("beer").entries[0]?.meaning, "bear")
  assert.deepEqual(new KaomojiDictionary(pack, "tr").search("posta kodu").entries, [])
  assert.ok(!en.search("not happy").entries.some(entry => entry.meaning === "happy"))
})

test("a scope preserves emoji, fragments and literal faces including internal spaces", () => {
  for (const query of ["kaomoji 😂", "😂 kaomoji", "顔文字😂", "😂颜文字"]) {
    const result = en.search(query)
    assert.ok(result.isExplicit)
    assert.deepEqual(result.entries, en.search("😂").entries, query)
  }
  for (const text of [":D", "ಠ_ಠ", "( ͡° ͜ʖ ͡°)", flip]) {
    assert.equal(en.search("text faces " + text).entries[0]?.text, text)
  }
  const ascii = en.search("ASCII :(")
  assert.equal(ascii.entries[0]?.text, ":(")
  assert.ok(ascii.entries.every(entry => /^[\x20-\x7e]+$/.test(entry.text)))
  for (const query of ["(づ", "ò_ó", "┻━"]) {
    const values = en.search(query).entries
    assert.ok(values.length)
    assert.deepEqual(en.search(query.normalize("NFD")).entries, values)
    assert.deepEqual(en.search(query + " kaomoji").entries, values)
  }
})

test("short accentless alternatives stay with their own language", () => {
  for (const [locale, word, plain, meaning] of [
    ["vi", "hát", "hat", "sing"], ["vi", "bắt", "bat", "catch"], ["tr", "aşk", "ask", "love"]
  ]) {
    const local = new KaomojiDictionary(pack, locale)
    assert.equal(local.search(plain).entries[0]?.meaning, meaning, plain)
    assert.equal(en.search(word).entries[0]?.meaning, meaning, word)
    assert.ok(!en.search(plain).entries.some(entry => entry.meaning === meaning), plain)
  }
  assert.equal(en.search("I'm too shy to ask").entries[0]?.meaning, "bashful")
  const german = new KaomojiDictionary(pack, "de")
  for (const marker of ["", "kaomoji ", "ASCII "]) {
    for (const word of ["tot", "Tot", "TOT"]) {
      const result = german.search(marker + word)
      assert.equal(result.entries[0]?.meaning, "dead")
      assert.equal(result.isExplicit, Boolean(marker))
    }
    assert.equal(german.search(marker + "ToT").entries[0]?.text, "ToT")
  }
  assert.equal(en.search("I am trying not to cry").entries[0]?.meaning, "teary")
  assert.equal(en.search("I am on the verge of tears").entries[0]?.meaning, "teary")
  assert.deepEqual(en.search("I'm trying not to laugh").entries, en.search("trying not to laugh").entries)
})

test("conversational wording preserves personal reactions, negation and idioms", () => {
  for (const [locale, query, expected] of [
    ["en", "I am so sorry", "sorry"], ["en", "I'm so sorry", "sorry"], ["en", "I feel so sad", "sad"],
    ["en", "I am so grateful", "thanks"], ["en", "my face when I'm so scared", "scared"],
    ["en", "I am all peopled out", "exhausted"], ["en", "I’m all peopled out", "exhausted"],
    ["en", "I cannot argue without crying", "angry-cry"], ["en", "I can't argue without crying", "angry-cry"],
    ["en", "I have got a lump in my throat", "teary"], ["en", "I feel blue", "sad"],
    ["en", "literally so tired rn", "tired"], ["en", "when you’re dead inside", "dead"],
    ["en", "I honestly don't know", "shrug"], ["en", "I am not happy", "sad"],
    ["en", "fighting back tears", "teary"], ["en", "tired but happy", "tired"],
    ["en", "trying to be brave", "determined"], ["en", "smiling to hide the pain", "bittersweet"],
    ["de", "ich bin gerade nervös", "nervous"], ["es", "hoy me siento triste", "sad"],
    ["fr", "je suis vraiment déçu", "disappointed"], ["pt", "estou me sentindo muito feliz", "happy"],
    ["ar", "أنا حاسس إني حزين", "sad"], ["ko", "나 진짜 너무 피곤해", "tired"],
    ["ja", "嬉し泣きって感じ", "moved"], ["zh", "我真的好想你", "miss-you"],
    ["zh-Hant", "我現在很緊張", "nervous"]
  ]) {
    const dictionary = locale === "en" ? en : new KaomojiDictionary(pack, locale)
    assert.equal(dictionary.search(query).entries[0]?.meaning, expected, query)
  }
  assert.ok(!en.search("I am not angry").entries.some(entry => entry.meaning === "angry"))
})

test("localized conversational frames preserve the underlying emotion", () => {
  const id = pack.keys.indexOf("nervous")
  for (const [locale, start, end] of rows("kaomoji/frames.tsv")) {
    const dictionary = new KaomojiDictionary(pack, locale)
    const name = pack.labels[locale][id]
    const space = ["ja", "zh", "th"].includes(locale) ? "" : " "
    const phrases = [...split(start).map(text => text + space + name), ...split(end).map(text => name + space + text)]
    for (const phrase of phrases) {
      assert.ok(dictionary.search(phrase).entries.some(entry => entry.meaning === "nervous"), phrase)
    }
  }
})

test("ordinary objects, malformed text and near misses cannot expose exact-only reactions", () => {
  for (const query of [
    "", "  ", null, 3, "👍🏾", "U+1F600", "☕☕", "heart".repeat(150), "stf", "stfu!", "please stfu",
    "pissed off!", "please pissed off", "green apple", "kitchen table", "tennis racket",
    "parking garage", "new york", "cactus", "cooking", "trash can", "xqzzyy"
  ]) assert.deepEqual(en.search(query).entries, [], String(query))
  assert.ok(en.search("stfu").entries.length)
  assert.deepEqual(en.search("stfu", { includeSensitive: false }).entries, [])
  assert.ok(en.search("pissed off").entries.length)
  assert.deepEqual(en.search("pissed off", { includeSensitive: false }).entries, [])
})

test("restricted expressions never fall back to a partial or corrected match", () => {
  for (const language of languages) {
    const dictionary = new KaomojiDictionary(pack, language)
    const terms = rows("colloquial/" + language + ".tsv").flatMap(([, aliases]) => split(aliases))
    for (const term of new Set(terms)) {
      assert.deepEqual(dictionary.search(term, { includeSensitive: false }).entries, [], term)
      assert.deepEqual(dictionary.search(term + "!").entries, [], term)
    }
  }
  assert.ok(en.search("flipping someone off").entries.length)
  for (const term of ["[flipping someone off]", "kaomoji flipping someone off", "please flipping someone off"]) {
    assert.deepEqual(en.search(term, { prefix: false }).entries, [], term)
  }
})
