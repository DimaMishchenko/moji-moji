import { absolute, attr, download, folder, hreflang, json, locales, repo } from "./site.mjs"
import { articleExamples } from "./examples.mjs"

const site = { "@type": "WebSite", "@id": absolute("#site"), name: "Moji Moji", url: absolute("") }
const publisher = {
  "@type": "Organization", name: "Moji Moji", url: site.url,
  logo: absolute("assets/moji-moji.png"), sameAs: repo
}

const author = { "@type": "Organization", name: "Moji Moji", url: repo }

function shareImage(post, lang) {
  return post?.card ? absolute(folder(lang) + post.path + "share.jpg") : absolute(`assets/${post?.cover || "share"}.png`)
}

function posting(post, lang) {
  const url = absolute(folder(lang) + post.path)
  const app = { "@id": absolute(folder(lang) + "#app") }
  const video = post.subject ? articleExamples(post).filter(item => item.clip).map(item => ({
    "@type": "VideoObject", name: post.title + " · " + item.label,
    description: item.alt, thumbnailUrl: url + item.src,
    uploadDate: post.date, contentUrl: url + item.clip, inLanguage: lang
  })) : []
  return {
    "@type": "BlogPosting", "@id": url + "#post", url, headline: post.title,
    datePublished: post.date, inLanguage: lang, author, publisher,
    description: post.description, image: shareImage(post, lang),
    isAccessibleForFree: true, mainEntityOfPage: { "@id": url + "#page" },
    isPartOf: { "@id": absolute(folder(lang) + "blog/#blog") },
    about: post.subject ? { "@type": "Thing", name: post.subject } : app,
    mentions: post.subject ? app : undefined,
    video: video.length ? video : undefined
  }
}

function schema(page, info) {
  const { lang, strings: t, path, post, articles } = page
  const { title, description, url, image } = info
  const current = {
    "@type": path === "blog/" ? "CollectionPage" : "WebPage", "@id": url + "#page",
    name: title, url, description, inLanguage: lang, isPartOf: { "@id": site["@id"] },
    primaryImageOfPage: { "@type": "ImageObject", url: image, width: 1200, height: 630 }
  }
  const graph = [site, current]
  if (!path) {
    current.mainEntity = {
      "@type": "SoftwareApplication", "@id": url + "#app", name: "Moji Moji",
      url, description, applicationCategory: "UtilitiesApplication", operatingSystem: "macOS 26+",
      processorRequirements: "Apple silicon", inLanguage: locales, image: publisher.logo,
      isAccessibleForFree: true, license: absolute("licenses/"),
      featureList: [t.languagesTitle, t.shortcutHint, t.kaomojiTitle, `${t.gifTitle} ${t.gifBody}`, t.cloudBody,
        t.selectionBody, t.formatsBody, t.tonesBody, t.stickersBody, t.collectionBody, t.imageBody],
      downloadUrl: download, offers: { "@type": "Offer", price: 0, priceCurrency: "USD", url: download },
      publisher, sameAs: repo
    }
    current.hasPart = {
      "@type": "FAQPage", "@id": url + "#faq", name: t.questionsTitle, inLanguage: lang,
      mainEntity: t.questions.map(([name, text]) => ({
        "@type": "Question", name, acceptedAnswer: { "@type": "Answer", text }
      }))
    }
  } else {
    const crumbs = [[t.home, ""], page.document ? [page.document.title, path] : [t.blog, "blog/"]]
    if (post) crumbs.push([post.title, path])
    current.breadcrumb = {
      "@type": "BreadcrumbList", itemListElement: crumbs.map(([name, route], index) => ({
        "@type": "ListItem", name, item: absolute(folder(lang) + route), position: index + 1
      }))
    }
    if (!page.document) current.mainEntity = post ? posting(post, lang) : {
      "@type": "Blog", "@id": url + "#blog", name: t.blogTitle, inLanguage: lang, url,
      blogPost: articles.map(item => posting(item, lang))
    }
  }
  return { "@context": "https://schema.org", "@graph": graph }
}

export function head(page) {
  const { strings: t, lang, translations, hub, path, post } = page
  const url = absolute(folder(lang) + path)
  const heading = page.document?.title ?? post?.title ?? (path ? t.blogSearchTitle : t.title)
  const title = heading.includes("Moji Moji") ? heading : heading + " · Moji Moji"
  const description = page.document?.description ?? post?.description ?? (path ? t.blogDescription : t.description)
  const image = shareImage(post, lang)
  const ogLocale = new Intl.Locale(lang).maximize()
  const alternates = translations.map(code =>
    `<link rel="alternate" hreflang="${hreflang(code)}" href="${attr(absolute(folder(code) + path))}">`
  ).join("\n  ")
  return `<title>${attr(title)}</title>
  <meta name="description" content="${attr(description)}">
  <meta name="robots" content="max-image-preview:large">
  <link rel="canonical" href="${attr(url)}">
  ${alternates}
  <link rel="alternate" hreflang="x-default" href="${attr(absolute(path))}">
  <link rel="alternate" type="application/atom+xml" title="${attr(t.blogTitle)}" href="${hub}blog/feed.xml">
  <meta property="og:type" content="${post ? "article" : "website"}">${post ? `
  <meta name="author" content="${author.name}">
  <meta property="article:published_time" content="${post.date}">` : ""}
  <meta property="og:site_name" content="Moji Moji">
  <meta property="og:locale" content="${ogLocale.language}_${ogLocale.region}">
  <meta property="og:title" content="${attr(title)}">
  <meta property="og:description" content="${attr(description)}">
  <meta property="og:url" content="${attr(url)}">
  <meta property="og:image" content="${attr(image)}">
  <meta property="og:image:type" content="${post?.card ? "image/jpeg" : "image/png"}">
  <meta property="og:image:width" content="1200">
  <meta property="og:image:height" content="630">
  <meta property="og:image:alt" content="${attr(heading)}">${path ? "" : `
  <meta property="og:video" content="${attr(absolute("assets/share.mp4"))}">
  <meta property="og:video:type" content="video/mp4">
  <meta property="og:video:width" content="1200">
  <meta property="og:video:height" content="630">`}
  <meta name="twitter:card" content="summary_large_image">
  <script type="application/ld+json">${json(schema(page, { title, description, url, image }))}</script>`
}

export function feed({ lang, strings: t, articles }) {
  const blog = absolute(folder(lang) + "blog/")
  return `<?xml version="1.0" encoding="utf-8"?>
<feed xmlns="http://www.w3.org/2005/Atom" xml:lang="${lang}">
  <title>${attr(t.blogTitle)}</title>
  <id>${attr(blog)}</id>
  <link rel="self" href="${attr(blog)}feed.xml"/>
  <link rel="alternate" href="${attr(blog)}"/>
  <updated>${articles[0].date}</updated>
  <author><name>${author.name}</name><uri>${author.url}</uri></author>
  ${articles.map(post => {
    const url = attr(absolute(folder(lang) + post.path))
    return `<entry>
    <title>${attr(post.title)}</title>
    <link href="${url}"/>
    <id>${url}</id>
    <published>${post.date}</published>
    <updated>${post.date}</updated>
    <summary>${attr(post.description)}</summary>
  </entry>`
  }).join("\n  ")}
</feed>
`
}

export function sitemap(paths) {
  return `<?xml version="1.0" encoding="utf-8"?>
<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
${paths.map(path => `  <url><loc>${attr(absolute(path))}</loc></url>`).join("\n")}
</urlset>
`
}
