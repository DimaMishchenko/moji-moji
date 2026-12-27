import test from "node:test"
import assert from "node:assert/strict"
import { load } from "../tools/load.mjs"
import { normalize, variations, unwrap } from "../src/language.mjs"

const vocabulary = {
  en: [["skies", "sky"], ["running", "run"], ["carried", "carry"], ["buses", "bus"]],
  es: [["peces", "pez"], ["gatitos", "gato"], ["cansadísima", "cansada"]],
  pt: [["corações", "coração"], ["gatinhas", "gata"], ["animais", "animal"]],
  fr: [["chevaux", "cheval"], ["joyeuses", "joyeux"], ["fatiguées", "fatigué"]],
  de: [["Katzen", "Katze"], ["Hunden", "Hund"], ["Kuehe", "Kühe"]],
  cs: [["kočkou", "kočka"], ["srdíčku", "srdíčko"], ["hradem", "hrad"]],
  ru: [["кошкой", "кошка"], ["собаками", "собака"], ["счастливая", "счастливый"]],
  uk: [["собакою", "собака"], ["зірки", "зірка"], ["веселого", "веселий"]],
  id: [["kucingnya", "kucing"], ["bersepeda", "sepeda"], ["rumahku", "rumah"]],
  hi: [["बिल्लियाँ", "बिल्ली"], ["फूलों", "फूल"], ["कुत्ते", "कुत्ता"]],
  bn: [["বিড়ালটা", "বিড়াল"], ["ফুলের", "ফুল"], ["হাতগুলো", "হাত"]],
  zh: [["哈哈哈哈哈", "哈哈"]],
  ja: [["嬉しかった", "嬉しい"], ["寝てる", "寝る"], ["笑ってる", "笑う"]]
}

for (const [locale, examples] of Object.entries(vocabulary)) {
  test(locale + " recovers likely dictionary forms", () => {
    for (const [word, base] of examples) {
      assert.ok(variations(normalize(word), locale).has(normalize(base)), word + " → " + base)
    }
  })
}

test("an exact sense cannot be diluted by an unrelated stem", () => {
  const en = load("en")
  assert.ok(!en.search("coding").some(entry => entry.emoji === "🐟"))
  assert.ok(!en.search("just kidding").some(entry => entry.emoji === "🧒"))
  assert.ok(!en.search("money down the drain").some(entry => entry.emoji === "🫩"))
  assert.equal(en.search("i could use a nap")[0]?.emoji, "😴")
  assert.equal(en.search("pizzzzzza")[0]?.emoji, "🍕")
  assert.equal(en.search("xylophone234765").length, 0)
})

test("carriers can surround a request but never erase a whole query", () => {
  for (const [locale, original, core, accepted] of [
    ["fr", "je voudrais une pomme s'il vous plaît", "une pomme", ["🍎", "🍏"]],
    ["es", "dame un corazón rojo por favor", "un corazón rojo", ["❤️"]],
    ["pt", "eu queria um coração vermelho por favor", "um coração vermelho", ["❤️"]],
    ["de", "ich hätte gern Katzen bitte", "Katzen", ["🐈", "🐱"]],
    ["ru", "покажи мне собаку пожалуйста", "собаку", ["🐶", "🐕"]],
    ["uk", "знайди собаку будь ласка", "собаку", ["🐶", "🐕"]],
    ["cs", "ukaž mi kočku prosím", "kočku", ["🐈", "🐱"]],
    ["id", "aku mau kucingnya dong", "kucingnya", ["🐈", "🐱"]],
    ["bn", "আমাকে বিড়ালটা দাও", "বিড়ালটা", ["🐈", "🐱"]],
    ["hi", "मुझे बिल्लियाँ दिखाओ", "बिल्लियाँ", ["🐈", "🐱"]],
    ["ja", "赤いハートの絵文字がほしい", "赤いハート", ["❤️"]],
    ["zh", "我想要一只猫的表情", "猫", ["🐈", "🐱"]]
  ]) {
    const dictionary = load(locale)
    const frames = dictionary.pack.frames
    assert.equal(unwrap(normalize(original), frames), normalize(core), original)
    assert.ok(dictionary.search(original).some(hit => accepted.includes(hit.emoji)), original)
    for (const frame of frames.flat()) assert.ok(unwrap(frame, frames))
  }
})

test("accented spellings break ties without requiring an accent keyboard", () => {
  const es = load("es")
  const pt = load("pt")
  const vi = load("vi")
  assert.equal(es.search("papá")[0]?.emoji, "👨")
  assert.equal(es.search("papa")[0]?.emoji, "🥔")
  assert.equal(pt.search("avó")[0]?.emoji, "👵")
  assert.equal(pt.search("avô")[0]?.emoji, "👴")
  assert.ok(vi.search("mắt").some(hit => hit.emoji === "👁️"))
  assert.ok(!vi.search("mặt").some(hit => hit.emoji === "👁️"))
  assert.ok(vi.search("mật").some(hit => hit.emoji === "🍯"))
  assert.ok(!vi.search("mật").some(hit => hit.emoji === "👁️"))
  assert.equal(vi.search("dâu")[0]?.emoji, "🍓")
  for (const phrase of ["trái tim đỏ", "trai tim do"]) assert.equal(vi.search(phrase)[0]?.emoji, "❤️")
})

test("script-specific articles, case endings, plural markers and classifiers", () => {
  const probes = {
    ar: [["كَلْب", "🐕🐶"], ["القطة", "🐈🐱"], ["قِطَّة", "🐈🐱"]],
    fil: [["mga aso", "🐕🐶"], ["pahingi ng pusa po", "🐈🐱"]],
    it: [["l'amore", "❤️😍"], ["i gatti", "🐈🐱"], ["gli alberi", "🌳🌲"]],
    ko: [["고양이를", "🐈🐱"], ["강아지이모티콘", "🐕🐶"], ["빨간 하트", "❤️"]],
    nl: [["huisjes", "🏠🏡"], ["katten", "🐈🐱"], ["honden", "🐕🐶"]],
    pl: [["pokaż mi psy", "🐕🐶"], ["kota", "🐈🐱"], ["kwiatów", "🌸🌼🌺💐🌷"]],
    th: [["ขออีโมจิรูปแมวหน่อย", "🐈🐱"], ["๕๕๕", "🤣😆😂"], ["หัวใจสีแดง", "❤️"]],
    tr: [["köpekler", "🐕🐶"], ["köpeği", "🐕🐶"], ["kirmizi kalp", "❤️"]],
    vi: [["con mèo", "🐱🐈"], ["chó", "🐕🐶"]]
  }
  for (const [locale, examples] of Object.entries(probes)) {
    const dictionary = load(locale)
    for (const [term, expected] of examples) {
      assert.ok(dictionary.search(term).some(entry => expected.includes(entry.emoji)), locale + " " + term)
    }
  }
})

test("numerals and letter folding preserve native input", () => {
  assert.equal(normalize("٩۸७৬๕"), "98765")
  assert.equal(normalize("قِـــطَّة"), normalize("قطة"))
  assert.equal(normalize("KIRMIZI"), normalize("kırmızı"))
  assert.equal(normalize("ĐỒNG HỒ"), normalize("dong ho"))
  assert.equal(load("ar").search("٣")[0]?.emoji, "3️⃣")
})

test("phrase boundaries preserve the spelling of an accented subject", () => {
  const cases = [
    ["pt", "minha avó", "👵"], ["pt", "meu avô", "👴"], ["es", "dame un moño", "🎀"],
    ["es", "papá por favor", "👨"], ["en", "rosé please", "🍷"]
  ]
  for (const [locale, text, emoji] of cases) assert.equal(load(locale).search(text)[0]?.emoji, emoji, text)
  assert.ok(!load("fr").search("je suis déprimé").some(hit => hit.emoji === "🪳"))
  assert.ok(!load("vi").search("mình muốn cưới").some(hit => hit.emoji === "☺️"))
})

test("role and direction qualifiers select a real member of the requested family", () => {
  const cases = [
    ["en", "gender neutral doctor", "🧑‍⚕️"], ["en", "lady runner", "🏃‍♀️"],
    ["en", "male nurse medium skin", "👨🏽‍⚕️"], ["en", "nonbinary singer", "🧑‍🎤"],
    ["en", "woman walking right", "🚶‍♀️‍➡️"], ["en", "woman walking left", "🚶‍♀️"],
    ["en", "neutral face", "😐"], ["en", "left arrow", "⬅️"],
    ["es", "mujer corriendo a la derecha", "🏃‍♀️‍➡️"], ["pt", "mulher correndo para a direita", "🏃‍♀️‍➡️"],
    ["fr", "femme médecin", "👩‍⚕️"], ["fr", "homme qui court vers la droite", "🏃‍♂️‍➡️"],
    ["ru", "мужчина бежит вправо", "🏃‍♂️‍➡️"], ["uk", "чоловік програміст", "👨‍💻"],
    ["vi", "nữ bác sĩ", "👩‍⚕️"], ["zh", "向右跑步的女人", "🏃‍♀️‍➡️"],
    ["ar", "رجل يركض إلى اليمين", "🏃‍♂️‍➡️"], ["ja", "右向きの女性ランナー", "🏃‍♀️‍➡️"]
  ]
  const dictionaries = new Map()
  for (const [locale, text, emoji] of cases) {
    if (!dictionaries.has(locale)) dictionaries.set(locale, load(locale))
    assert.equal(dictionaries.get(locale).search(text)[0]?.emoji, emoji, text)
  }
  assert.ok(!dictionaries.get("en").search("woman not running").some(hit => hit.emoji.startsWith("🏃")))
})

test("Chinese character variants share unambiguous forms without collapsing unrelated readings", () => {
  const zh = load("zh")
  for (const [a, b, expected] of [["点赞", "點贊", "👍"], ["开会", "開會", "🧑‍💼"], ["谢谢", "謝謝", "🙏"]]) {
    assert.equal(zh.normalize(a), zh.normalize(b))
    assert.ok(zh.search(a).some(h => h.emoji === expected))
    assert.ok(zh.search(b).some(h => h.emoji === expected))
  }
  assert.notEqual(zh.normalize("髮"), zh.normalize("發"))
  assert.notEqual(zh.normalize("鐘"), zh.normalize("鍾"))
  assert.notEqual(load("ja").normalize("国"), load("ja").normalize("國"))
})

test("explicit flag requests support common local descriptors, cases and word order", () => {
  const cases = [
    ["ar", "العلم المصري", "🇪🇬"], ["bn", "বাংলাদেশের পতাকা", "🇧🇩"], ["cs", "česká vlajka", "🇨🇿"],
    ["de", "französische Flagge", "🇫🇷"], ["en", "Japanese flag", "🇯🇵"], ["es", "bandera mexicana", "🇲🇽"],
    ["fil", "watawat ng Pilipinas", "🇵🇭"], ["fr", "drapeau d’Italie", "🇮🇹"], ["hi", "भारत का झंडा", "🇮🇳"],
    ["id", "bendera RI", "🇮🇩"], ["it", "bandiera tedesca", "🇩🇪"], ["ja", "アメリカの国旗", "🇺🇸"],
    ["ko", "한국 국기", "🇰🇷"], ["nl", "Japanse vlag", "🇯🇵"], ["pl", "flaga Niemiec", "🇩🇪"],
    ["pt", "bandeira brasileira", "🇧🇷"], ["ru", "флаг Украины", "🇺🇦"], ["th", "ธงชาติอเมริกา", "🇺🇸"],
    ["tr", "Türk bayrağı", "🇹🇷"], ["uk", "прапор Італії", "🇮🇹"], ["vi", "lá cờ Việt Nam", "🇻🇳"],
    ["zh", "台灣國旗", "🇹🇼"]
  ]
  for (const [locale, text, target] of cases) assert.equal(load(locale).search(text)[0]?.emoji, target, text)
  const en = load("en")
  assert.equal(en.search("turkey")[0].emoji, "🦃")
  assert.equal(en.search("flag of Turkey")[0].emoji, "🇹🇷")
  assert.equal(en.search("red flag")[0].emoji, "🚩")
  assert.equal(en.search("flag football")[0].emoji, "🏈")
})

test("descriptive queries preserve names and avoid unrelated fragments and longer words", () => {
  const en = load("en")
  for (const [query, allowed] of [
    ["small cat", ["🐈", "🐱"]], ["blue cat", ["🐈", "🐱"]], ["blue tractor", ["🚜"]],
    ["good book", ["📖", "📕", "📘", "📗", "📙"]], ["bad book", ["📖", "📕", "📘", "📗", "📙"]],
    ["small bug", ["🐛"]], ["a very tiny horse", ["🐎", "🐴"]]
  ]) {
    const results = en.search(query)
    assert.ok(allowed.includes(results[0]?.emoji), query)
    assert.ok(!results.some(row => ["🐭", "🐁", "🦸", "🦹", "🩹", "🟦"].includes(row.emoji)), query)
  }
  assert.equal(en.search("blue tractor")[0].via, "related")
  assert.equal(en.search("blue tractor")[0].match, "tractor")
  assert.equal(en.search("blue car")[0].emoji, "🚙")
  assert.equal(en.search("sad cat")[0].emoji, "😿")
  assert.equal(en.search("hot dog")[0].emoji, "🌭")
  assert.equal(en.search("red he")[0].emoji, "❤️")
})

test("adjectives can qualify nouns on either side and with no intervening space", () => {
  for (const [locale, query] of [
    ["ar", "جرار أزرق"], ["bn", "নীল ট্রাক্টর"], ["cs", "modrý traktor"], ["de", "blauer Traktor"],
    ["en", "blue tractor"], ["es", "tractor azul"], ["fil", "asul na traktor"], ["fr", "tracteur bleu"],
    ["hi", "नीला ट्रैक्टर"], ["id", "traktor biru"], ["it", "trattore blu"], ["ja", "青いトラクター"],
    ["ko", "파란 트랙터"], ["nl", "blauwe tractor"], ["pl", "niebieski traktor"], ["pt", "trator azul"],
    ["ru", "синий трактор"], ["th", "รถแทรกเตอร์สีน้ำเงิน"], ["tr", "mavi traktör"], ["uk", "синій трактор"],
    ["vi", "máy kéo màu xanh"], ["zh", "蓝色拖拉机"]
  ]) assert.equal(load(locale).search(query)[0]?.emoji, "🚜", query)
})

test("literal subjects survive coincidental spelling and unrelated word pairs", () => {
  for (const [locale, query] of [
    ["tr", "büyük köpek"], ["cs", "velký pes"], ["fil", "malaking aso"], ["vi", "chó lớn"]
  ]) {
    const result = load(locale).search(query)
    assert.ok(["🐕", "🐶"].includes(result[0]?.emoji), query)
    assert.ok(!result.some(item => ["🦈", "5️⃣", "🕔", "😁"].includes(item.emoji)), query)
  }
})

test("accented words can disambiguate phrases after accent folding", () => {
  const vi = load("vi")
  assert.equal(vi.normalize("chó đen"), vi.normalize("chờ đèn"))
  assert.equal(vi.search("chó đen")[0].emoji, "🐕")
  assert.equal(vi.search("con chó đen".normalize("NFD"))[0].emoji, "🐕")
  for (const phrase of ["chờ đèn", "cho den", "chờ den"]) assert.equal(vi.search(phrase)[0].emoji, "🚥")
  assert.equal(vi.search("mèo dễ thương")[0].emoji, "🐈")
  assert.equal(vi.search("ngựa màu xanh dương")[0].emoji, "🐎")
})

test("multiword colors, inflected adjectives and compact descriptions retain the subject", () => {
  for (const [locale, query, glyph] of [
    ["zh", "浅蓝色的拖拉机", "🚜"], ["de", "hellblauer Traktor", "🚜"],
    ["es", "tractor azul marino", "🚜"], ["pt", "trator azul marinho", "🚜"],
    ["en", "light blue cat", "🐈"], ["id", "kucing biru muda", "🐈"]
  ]) assert.equal(load(locale).search(query)[0]?.emoji, glyph, query)
})
