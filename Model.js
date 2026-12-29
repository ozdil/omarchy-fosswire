// Pure data helpers for the FOSSWire plugin. No QML here, so the functions
// can be checked outside the shell (tests/model.test.mjs runs them under node).

var SITE = "https://fosswire.org"
var ALLOWED_HOSTS = ["fosswire.org"]
var REPO_URL = "https://github.com/ozdil/omarchy-fosswire"

var MAX_FEED_BYTES = 2 * 1024 * 1024
var MAX_STATE_BYTES = 64 * 1024
var MAX_TITLE_LEN = 300
var MAX_SUMMARY_LEN = 1200
var MAX_SOURCE_LEN = 120
var MAX_SLUG_LEN = 200

// Every language of the site's language menu, in the site's order.
var LANGUAGES = ["en", "tr", "de", "es", "fr", "it", "pt", "ru", "ja", "zh", "ko", "ar", "nl", "pl", "sv", "uk", "hi"]

// Native names, shown in the panel's language picker.
var LANGUAGE_NAMES = {
  en: "English", tr: "Türkçe", de: "Deutsch", es: "Español", fr: "Français", it: "Italiano",
  pt: "Português", ru: "Русский", ja: "日本語", zh: "中文", ko: "한국어", ar: "العربية",
  nl: "Nederlands", pl: "Polski", sv: "Svenska", uk: "Українська", hi: "हिन्दी"
}

var UNSAFE_CHARS_RE = /[\s\x00-\x1f\x7f-\x9f\xa0\u200b-\u200f\u2028-\u202e\u2066-\u2069\ufeff\\]/
var STRIP_CTRL_RE = /[\x00-\x08\x0b\x0c\x0e-\x1f\x7f-\x9f\u200b-\u200f\u202a-\u202e\u2066-\u2069\ufeff]/g

function hasOwn(obj, key) {
  return obj !== null && obj !== undefined && Object.prototype.hasOwnProperty.call(obj, key)
}

function clampInt(value, fallback, min, max) {
  var n = parseInt(value, 10)
  if (isNaN(n) || !isFinite(n)) n = fallback
  if (min !== undefined && n < min) return min
  if (max !== undefined && n > max) return max
  return n
}

function isValidDomain(domain) {
  var d = String(domain === null || domain === undefined ? "" : domain).trim().toLowerCase().replace(/\.$/, "")
  if (d === "" || d.length > 253) return false
  if (d.indexOf(".") === -1) return false
  if (d.indexOf("*") !== -1 || d.indexOf("/") !== -1 || d.indexOf("\\") !== -1) return false
  if (/^\d{1,3}(?:\.\d{1,3}){3}$/.test(d)) return false
  var labels = d.split(".")
  for (var i = 0; i < labels.length; i++) {
    if (!/^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$/.test(labels[i])) return false
  }
  var tld = labels[labels.length - 1]
  if (!/^[a-z]{2,63}$/.test(tld) && !/^xn--[a-z0-9-]{2,59}$/.test(tld)) return false
  return true
}

function safeHttpsUrl(raw, allowedHosts) {
  if (typeof raw !== "string") return ""
  var text = raw.trim()
  if (text === "" || text.length > 2048) return ""
  if (UNSAFE_CHARS_RE.test(text)) return ""
  var m = /^https:\/\/([^/?#]+)((?:[/?#].*)?)$/i.exec(text)
  if (!m) return ""
  var authority = m[1]
  if (authority.indexOf("@") !== -1) return ""
  var host = authority
  var port = ""
  var colon = authority.lastIndexOf(":")
  var portNum = 0
  if (colon !== -1) {
    port = authority.substring(colon + 1)
    host = authority.substring(0, colon)
    if (!/^\d{1,5}$/.test(port)) return ""
    portNum = Number(port)
    if (!isFinite(portNum) || portNum < 1 || portNum > 65535) return ""
  }
  var cleanHost = host.toLowerCase().replace(/\.$/, "")
  if (!isValidDomain(cleanHost)) return ""
  if (Array.isArray(allowedHosts) && allowedHosts.length > 0) {
    var allowed = false
    for (var i = 0; i < allowedHosts.length; i++) {
      if (String(allowedHosts[i] || "").toLowerCase().replace(/\.$/, "") === cleanHost) {
        allowed = true
        break
      }
    }
    if (!allowed) return ""
  }
  return "https://" + cleanHost + (port !== "" ? ":" + String(portNum) : "") + m[2]
}

function isValidSlug(slug) {
  if (typeof slug !== "string") return false
  var s = slug.trim()
  if (s === "" || s.length > MAX_SLUG_LEN) return false
  if (s !== slug) return false
  if (UNSAFE_CHARS_RE.test(s)) return false
  if (s.indexOf("/") !== -1 || s.indexOf("?") !== -1 || s.indexOf("#") !== -1 || s.indexOf("..") !== -1) return false
  if (s.charAt(0) === "-") return false
  return /^[a-zA-Z0-9._-]+$/.test(s)
}

function isLanguage(code) {
  var c = String(code === null || code === undefined ? "" : code).trim().toLowerCase()
  return LANGUAGES.indexOf(c) !== -1
}

// "pt-BR", "zh_CN.UTF-8", "de_DE@euro" and "tr" all name a site language by
// the code before the region; "C", "POSIX" and languages the site lacks do not.
function languageFromLocale(locale) {
  var raw = String(locale === null || locale === undefined ? "" : locale).trim().toLowerCase()
  if (raw === "" || raw === "c" || raw === "posix") return ""
  var code = raw.split(/[:\s_.@-]/)[0]
  return isLanguage(code) ? code : ""
}

// The PC's language from its locale variables, read the way gettext reads
// them: LANGUAGE ("de:en", a list in order of preference) first, unless the
// locale is C or POSIX; then LC_ALL, LC_MESSAGES and LANG. Each list entry
// that the site lacks is skipped, so "da:de" gives German.
function systemLanguage(env) {
  env = env || {}
  var locale = String(env.LC_ALL || env.LC_MESSAGES || env.LANG || "").trim()
  var base = locale.split(/[.@]/)[0].toUpperCase()
  if (base !== "C" && base !== "POSIX") {
    var wanted = String(env.LANGUAGE || "").split(":")
    for (var i = 0; i < wanted.length; i++) {
      var code = languageFromLocale(wanted[i])
      if (code) return code
    }
  }
  return languageFromLocale(locale)
}

// The reading language: the one picked in the panel, else the widget's
// `language` setting, else a display language chosen in Omarchy, else the
// PC's own language, else English.
function pickLanguage(saved, setting, shellLanguage, pcLanguage) {
  var savedNorm = String(saved === null || saved === undefined ? "" : saved).trim().toLowerCase()
  if (isLanguage(savedNorm)) return savedNorm
  var settingNorm = String(setting === null || setting === undefined ? "" : setting).trim().toLowerCase()
  if (isLanguage(settingNorm)) return settingNorm
  return languageFromLocale(shellLanguage) || languageFromLocale(pcLanguage) || "en"
}

function isRightToLeft(lang) {
  return languageFromLocale(lang) === "ar"
}

function isolateLtr(text, lang) {
  var s = String(text === null || text === undefined ? "" : text)
  if (s === "") return ""
  return isRightToLeft(lang) ? ("\u2066" + s + "\u2069") : s
}

function upperForLocale(text, lang) {
  var value = String(text === null || text === undefined ? "" : text)
  var primary = String(lang === null || lang === undefined ? "" : lang).trim().toLowerCase().split(/[:\s]/)[0]
  if (/^tr(?:[-_@.]|$)/i.test(primary) || /^az(?:[-_@.]|$)/i.test(primary)) {
    return value.replace(/i/g, "\u0130").replace(/\u0131/g, "I").toUpperCase()
  }
  return value.toUpperCase()
}

function feedUrl() {
  return SITE + "/api/v1/feed.json"
}

// The site is English only since 2026-10-26: the news is shown in English
// whatever the panel's interface language is.
function articleUrl(slug) {
  if (!isValidSlug(slug)) return ""
  return safeHttpsUrl(SITE + "/news/" + encodeURIComponent(slug), ALLOWED_HOSTS)
}

function homeUrl() {
  return SITE + "/"
}

function isSafeCodePoint(code) {
  if (isNaN(code) || code < 0x20 || code > 0x10ffff) return false
  if (code >= 0x7f && code <= 0x9f) return false
  if (code >= 0xd800 && code <= 0xdfff) return false
  if (code >= 0x200b && code <= 0x200f) return false
  if (code >= 0x202a && code <= 0x202e) return false
  if (code >= 0x2066 && code <= 0x2069) return false
  if (code === 0xfeff) return false
  return true
}

function decodeEntities(text) {
  var s = String(text === null || text === undefined ? "" : text)
  if (s.indexOf("&") === -1) return s
  var named = { amp: "&", lt: "<", gt: ">", quot: "\"", apos: "'", nbsp: "\u00a0" }
  return s.replace(/&(#x[0-9a-fA-F]+|#[0-9]+|[a-zA-Z]+);/g, function(whole, ref) {
    if (ref.charAt(0) === "#") {
      var code = ref.charAt(1) === "x" || ref.charAt(1) === "X" ? parseInt(ref.slice(2), 16) : parseInt(ref.slice(1), 10)
      if (!isSafeCodePoint(code)) return ""
      return String.fromCodePoint(code)
    }
    return hasOwn(named, ref) ? named[ref] : whole
  })
}

function sanitizeText(text, maxLen) {
  var decoded = decodeEntities(text)
  var cleaned = decoded.replace(STRIP_CTRL_RE, "").replace(/[\r\n\t]+/g, " ").replace(/ {2,}/g, " ").trim()
  if (maxLen && cleaned.length > maxLen) {
    return truncate(cleaned, maxLen)
  }
  return cleaned
}

function parseObject(raw, maxBytes) {
  if (typeof raw !== "string") return null
  var cap = (typeof maxBytes === "number" && maxBytes > 0) ? maxBytes : MAX_FEED_BYTES
  if (raw.length === 0 || raw.length > cap) return null
  try {
    var data = JSON.parse(raw)
    return data && typeof data === "object" && !Array.isArray(data) ? data : null
  } catch (e) {
    return null
  }
}

// The newest `limit` articles of feed.json.
function buildItems(feed, limit) {
  var max = (limit === undefined || limit === null) ? 12 : clampInt(limit, 12, 0, 100)
  var articles = feed && Array.isArray(feed.articles) ? feed.articles.slice() : []
  if (max <= 0 || !articles.length) return []

  articles.sort(function(a, b) {
    return (Date.parse(b && b.published_at || "") || 0) - (Date.parse(a && a.published_at || "") || 0)
  })

  var out = []
  for (var i = 0; i < articles.length && out.length < max; i++) {
    var art = articles[i]
    if (!art || typeof art !== "object") continue
    var url = articleUrl(art.slug)
    if (!url) continue
    out.push({
      slug: art.slug,
      title: sanitizeText(art.title, MAX_TITLE_LEN),
      takeaway: sanitizeText(art.takeaway || "", MAX_SUMMARY_LEN),
      source: sanitizeText(art.source || "", MAX_SOURCE_LEN),
      publishedAt: sanitizeIso(art.published_at),
      url: url
    })
  }
  return out
}

// Clips a bar label to `max` characters, never mid-surrogate-pair.
function truncate(text, max) {
  var chars = Array.from(String(text === null || text === undefined ? "" : text))
  if (!max || chars.length <= max) return chars.join("")
  return chars.slice(0, Math.max(1, max - 1)).join("").replace(/\s+$/, "") + "…"
}

// Index of the next language in the picker, wrapping round.
function cycleLanguage(lang, step) {
  var i = LANGUAGES.indexOf(lang)
  if (i === -1) return "en"
  var n = LANGUAGES.length
  return LANGUAGES[((i + (step || 1)) % n + n) % n]
}

function sanitizeIso(value) {
  if (typeof value !== "string") return ""
  var s = value.trim()
  if (s === "" || s.length > 64 || UNSAFE_CHARS_RE.test(s)) return ""
  return isNaN(Date.parse(s)) ? "" : s
}

// Saved state lives in a small file next to Omarchy's own widget state
// (weather.json): the language picked in the panel and the publication time
// of the newest story seen there, which tells the bar whether news is new.
function parseState(raw) {
  var data = parseObject(raw, MAX_STATE_BYTES) || {}
  var lang = typeof data.language === "string" ? data.language.trim().toLowerCase() : ""
  return {
    language: isLanguage(lang) ? lang : "",
    seenAt: sanitizeIso(data.seenAt)
  }
}

function serializeState(lang, seenAt) {
  var norm = String(lang === null || lang === undefined ? "" : lang).trim().toLowerCase()
  return JSON.stringify({
    language: isLanguage(norm) ? norm : "",
    seenAt: sanitizeIso(seenAt)
  }) + "\n"
}

function securityUrl() {
  return SITE + "/api/v1/security.json"
}

function securityPageUrl() {
  return SITE + "/security"
}

function buildAdvisories(sec, limit) {
  var max = (limit === undefined || limit === null) ? 10 : clampInt(limit, 10, 0, 100)
  var list = sec && Array.isArray(sec.advisories) ? sec.advisories.slice() : []
  if (max <= 0 || !list.length) return []
  var sevRank = { CRITICAL: 4, HIGH: 3, MEDIUM: 2, LOW: 1 }

  list.sort(function(a, b) {
    var ka = String(a && a.severity || "").toUpperCase()
    var kb = String(b && b.severity || "").toUpperCase()
    var sa = hasOwn(sevRank, ka) ? sevRank[ka] : 0
    var sb = hasOwn(sevRank, kb) ? sevRank[kb] : 0
    if (sb !== sa) return sb - sa
    return (Date.parse(b && b.published_at || "") || 0) - (Date.parse(a && a.published_at || "") || 0)
  })

  var out = []
  for (var i = 0; i < list.length && out.length < max; i++) {
    var adv = list[i]
    if (!adv || typeof adv !== "object") continue
    var url = articleUrl(adv.slug)
    if (!url) continue
    var rawCve = adv.cve_id || (Array.isArray(adv.advisory_ids) && adv.advisory_ids[0]) || "ADVISORY"
    var rawSev = sanitizeText(adv.severity || "UNRATED", 32).toUpperCase() || "UNRATED"
    out.push({
      cveId: sanitizeText(rawCve, 64) || "ADVISORY",
      severity: rawSev,
      cvss: (typeof adv.cvss === "number" && isFinite(adv.cvss)) ? adv.cvss : null,
      product: sanitizeText(adv.product || "", MAX_SOURCE_LEN),
      title: sanitizeText(adv.title || "", MAX_TITLE_LEN),
      summary: sanitizeText(adv.mitigation || adv.summary || "", MAX_SUMMARY_LEN),
      publishedAt: sanitizeIso(adv.published_at),
      url: url
    })
  }
  return out
}

// True when the newest story came out after the one last seen in the panel.
// Nothing seen yet counts as new, so a fresh install draws attention once.
function hasUnseen(items, seenAt) {
  if (!items || !items.length || !items[0]) return false
  var newest = Date.parse(items[0].publishedAt || "") || 0
  return newest > 0 && newest > (Date.parse(seenAt || "") || 0)
}
