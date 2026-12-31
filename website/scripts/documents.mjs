import { readdirSync } from "node:fs"
import MarkdownIt from "markdown-it"
import { attr, read, repo, root } from "./site.mjs"

const markdown = new MarkdownIt()
const dictionary = read("../dictionary/build/NOTICES.txt")
const licenses = [
  ["Sentry", read("../app/Resources/Sentry-LICENSE.txt")],
  ["Sparkle", read("../app/Resources/Sparkle-LICENSE.txt")],
  ["GitHub Octicons", read("assets/octicons-license.txt")],
  ["Website GIFs and stickers", read("assets/reaction-credits.txt")]
]
export const notices = [dictionary, ...licenses.map(([name, text]) => name + "\n" + text)].join("\n\n")

function renderMarkdown(file) {
  const source = read("../app/Resources/" + file)
    .replace(/^\*\*([^*\n]+)\*\*$/gm, (line, text) => text.startsWith("Moji Moji for Mac ·") ? line : "## " + text)
    .replace(repo + "/blob/main/LICENSE", "../licenses/")
  return markdown.render(source)
}

function renderLicenses() {
  const sources = readdirSync(root + "../dictionary/licenses").filter(file => file.endsWith(".txt")).sort()
  const allLicenses = [
    ["Moji Moji · Apache License 2.0", read("../LICENSE")],
    ["Emoji Dictionary", read("../dictionary/NOTICE")],
    ...sources.map(file => [file.slice(0, -4), read("../dictionary/licenses/" + file)]),
    ...licenses
  ]
  return `<p>Moji Moji is free and open source under the Apache License 2.0.</p>
    <div class="licenses">${allLicenses.map(([name, text]) => `<details>
      <summary>${attr(name)}</summary><pre>${attr(text.trim())}</pre>
    </details>`).join("")}</div>
    <p><a href="../notices.txt" download>Download all licenses and notices (.txt)</a></p>`
}

export const documents = [
  {
    id: "help", label: "help", title: "Help",
    description: "Learn the Mac picker, find keyboard shortcuts, search for emoji, browse GIFs and stickers with KLIPY and manage saved images.",
    content: renderMarkdown("Help.md")
  },
  {
    id: "privacy", label: "privacy", title: "Privacy policy",
    description: "How the website measures visits and how Moji Moji handles searches, selected text, KLIPY, optional AI requests, crash reports and usage statistics.",
    content: `<section class="website-privacy">
      <h2>This website</h2>
      <p>We use <a href="https://www.cloudflare.com/web-analytics/">Cloudflare Web Analytics</a> to measure visits, page views, referring sites and load times without analytics cookies. This measurement is limited to the website.</p>
      <p><a href="https://docs.github.com/en/pages/getting-started-with-github-pages/what-is-github-pages#data-collection">GitHub Pages</a> hosts the site and logs IP addresses for security.</p>
    </section>
    ${renderMarkdown("PrivacyPolicy.md")}`
  },
  {
    id: "terms", label: "terms", title: "Terms of use",
    description: "Terms of use for Moji Moji for Mac, including the open-source license, GIFs and stickers from KLIPY, optional AI services and provider costs.",
    content: renderMarkdown("TermsOfUse.md")
  },
  {
    id: "licenses", label: "notices", title: "Licenses",
    description: "Moji Moji’s Apache 2.0 license, notices for the emoji dictionary, Sentry, Sparkle and GitHub Octicons, and credits for the website’s GIFs and stickers.",
    content: renderLicenses()
  }
].map(doc => ({ ...doc, path: doc.id + "/" }))

export function documentPage({ document }) {
  return `<article class="document section">
    <h1>${attr(document.title)}</h1>
    <div class="document-copy">${document.content}</div>
  </article>`
}
