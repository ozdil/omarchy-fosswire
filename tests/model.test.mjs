import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";
import vm from "node:vm";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..");

function loadQmlJs(filename) {
  const raw = readFileSync(join(ROOT, filename), "utf8");
  const stripped = raw.replace(/^\s*\.pragma\s+library\s*$/gm, "");
  const context = vm.createContext({});
  vm.runInContext(stripped, context, { filename });
  return context;
}

const Model = loadQmlJs("Model.js");
const Strings = loadQmlJs("Strings.js");
const manifest = JSON.parse(readFileSync(join(ROOT, "manifest.json"), "utf8"));

test("manifest.json is valid and barWidget.schema matches defaults and QML clamping", () => {
  assert.equal(manifest.schemaVersion, 1);
  assert.equal(manifest.id, "org.fosswire.news");
  assert.equal(manifest.version, "1.5.0");
  assert.equal(manifest.author, "Ozan Özdil (ozdil)");
  assert.equal(manifest.license, "MIT");
  assert.equal(Object.hasOwn(manifest, "verified"), false);
  assert.deepEqual(manifest.kinds, ["bar-widget"]);
  assert.equal(manifest.entryPoints.barWidget, "BarWidget.qml");

  const defaults = manifest.barWidget.defaults;
  const schema = manifest.barWidget.schema;
  const schemaKeys = schema.map((entry) => entry.key);
  assert.deepEqual(schemaKeys.slice().sort(), Object.keys(defaults).sort());

  const byKey = Object.fromEntries(schema.map((entry) => [entry.key, entry]));
  for (const [key, value] of Object.entries(defaults)) {
    const entry = byKey[key];
    assert.ok(entry.label && entry.label.trim().length > 0, `Missing label for ${key}`);
    assert.equal(entry.defaultValue, value, `defaultValue mismatch for ${key}`);
    if (entry.type === "integer") {
      assert.equal(typeof value, "number");
      assert.ok(entry.min <= value && value <= entry.max, `default out of bounds for ${key}`);
      assert.ok(entry.step >= 1, `invalid step for ${key}`);
    } else if (entry.type === "boolean") {
      assert.equal(typeof value, "boolean");
    } else if (entry.type === "string") {
      assert.equal(typeof value, "string");
    } else {
      assert.fail(`Unexpected schema type for ${key}: ${entry.type}`);
    }
  }

  assert.equal(byKey.maxChars.min, 10);
  assert.equal(byKey.maxChars.max, 120);
  assert.equal(byKey.count.min, 3);
  assert.equal(byKey.count.max, 30);
  assert.equal(byKey.refreshMinutes.min, 5);
  assert.equal(byKey.refreshMinutes.max, 1440);
});

test("Strings.js covers all 17 languages with complete key parity and prototype-safe lookups", () => {
  const langs = Array.from(Model.LANGUAGES);
  assert.equal(langs.length, 17);
  assert.deepEqual(Object.keys(Strings.STRINGS).sort(), langs.slice().sort());

  const enKeys = Object.keys(Strings.STRINGS.en).sort();
  assert.ok(enKeys.includes("coffee"));
  assert.ok(enKeys.includes("empty"));
  assert.ok(enKeys.includes("loadingCve"));
  assert.ok(enKeys.includes("failedCve"));
  assert.ok(enKeys.includes("staleCve"));
  assert.ok(enKeys.includes("emptyCve"));

  const placeholderRe = /(\{[a-zA-Z0-9_]+\}|%\d+)/g;
  for (const lang of langs) {
    assert.ok(Model.LANGUAGE_NAMES[lang], `Missing native name for ${lang}`);
    const table = Strings.STRINGS[lang];
    assert.deepEqual(Object.keys(table).sort(), enKeys, `Key mismatch for ${lang}`);
    for (const key of enKeys) {
      const value = String(table[key] || "");
      assert.ok(value.trim().length > 0, `Empty translation for ${lang}.${key}`);
      const enPh = (String(Strings.STRINGS.en[key]).match(placeholderRe) || []).sort();
      const locPh = (value.match(placeholderRe) || []).sort();
      assert.deepEqual(locPh, enPh, `Placeholder mismatch for ${lang}.${key}`);
    }
  }

  assert.equal(Strings.t("xx", "latest"), "Latest news");
  assert.equal(Strings.t("toString", "latest"), "Latest news");
  assert.equal(Strings.t("__proto__", "latest"), "Latest news");
  assert.equal(Strings.t("tr", "toString"), "toString");
  assert.equal(Strings.table("constructor"), Strings.STRINGS.en);
  assert.equal(Strings.t("ar", "openSite").includes("\u2066fosswire.org\u2069"), true);
});

test("Model.js validates URLs, hosts, and slugs strictly", () => {
  assert.equal(Model.safeHttpsUrl("https://fosswire.org/"), "https://fosswire.org/");
  assert.equal(Model.safeHttpsUrl("https://FOSSWIRE.ORG:443/news/hello", Model.ALLOWED_HOSTS), "https://fosswire.org:443/news/hello");
  assert.equal(Model.safeHttpsUrl("https://github.com/ozdil/omarchy-fosswire"), "https://github.com/ozdil/omarchy-fosswire");
  assert.equal(Model.safeHttpsUrl("https://evil.example/news/hello", Model.ALLOWED_HOSTS), "");

  const badUrls = [
    "",
    "http://fosswire.org/",
    "javascript:alert(1)",
    "file:///etc/passwd",
    "data:text/html,hi",
    "https://user:pass@fosswire.org/",
    "https://fosswire.org\\@evil.example/",
    "https://127.0.0.1/",
    "https://localhost/",
    "https://--help",
    "https://*.fosswire.org/",
    "https://fosswire.org:0/",
    "https://fosswire.org:70000/",
    "https://fosswire.org:/",
    "https://fosswire.org/a b",
    "https://fosswire.org/a\nb",
    "https://fosswire.org/a\u202eb",
    "https://fosswire.org/a\u2066b",
    "https://fosswire.org/a\ufeffb",
    null,
    undefined,
  ];
  for (const url of badUrls) {
    assert.equal(Model.safeHttpsUrl(url), "", `Expected rejection for ${JSON.stringify(url)}`);
  }

  assert.equal(Model.articleUrl("linux-6-15-released"), "https://fosswire.org/news/linux-6-15-released");
  assert.equal(Model.articleUrl("CVE-2026-12345.patch"), "https://fosswire.org/news/CVE-2026-12345.patch");
  for (const badSlug of ["", "  ", "../secret", "a/b", "a\\b", "a?x=1", "a#frag", "-flag", "has space", "bad\u202eslug", "x".repeat(201), {}]) {
    assert.equal(Model.articleUrl(badSlug), "", `Expected slug rejection for ${JSON.stringify(badSlug)}`);
  }
});

test("Model.js resolves languages, RTL, LTR isolation, Turkish uppercasing, and cycling", () => {
  assert.equal(Model.isLanguage("tr"), true);
  assert.equal(Model.isLanguage("TR"), true);
  assert.equal(Model.isLanguage("zz"), false);

  assert.equal(Model.languageFromLocale("pt-BR"), "pt");
  assert.equal(Model.languageFromLocale("zh_CN.UTF-8"), "zh");
  assert.equal(Model.languageFromLocale("tr@latin"), "tr");
  assert.equal(Model.languageFromLocale("de:en"), "de");
  assert.equal(Model.languageFromLocale("C"), "");
  assert.equal(Model.languageFromLocale("POSIX"), "");

  assert.equal(Model.systemLanguage({ LANGUAGE: "da:de:en", LANG: "en_US.UTF-8" }), "de");
  assert.equal(Model.systemLanguage({ LANGUAGE: "tr:en", LC_ALL: "C" }), "");
  assert.equal(Model.systemLanguage({ LC_MESSAGES: "ja_JP.UTF-8" }), "ja");

  assert.equal(Model.pickLanguage("TR", "de", "fr", "en"), "tr");
  assert.equal(Model.pickLanguage("", "FR", "de", "en"), "fr");
  assert.equal(Model.pickLanguage("", "auto", "tr_TR.UTF-8", "en_US.UTF-8"), "tr");
  assert.equal(Model.pickLanguage("", "auto", "", "ar_SA.UTF-8"), "ar");
  assert.equal(Model.pickLanguage("", "auto", "", "xx_YY"), "en");

  assert.equal(Model.isRightToLeft("ar"), true);
  assert.equal(Model.isRightToLeft("ar_EG.UTF-8"), true);
  assert.equal(Model.isRightToLeft("en"), false);
  assert.equal(Model.isolateLtr("FOSSWIRE", "ar"), "\u2066FOSSWIRE\u2069");
  assert.equal(Model.isolateLtr("FOSSWIRE", "en"), "FOSSWIRE");
  assert.equal(Model.isolateLtr("", "ar"), "");

  assert.equal(Model.upperForLocale("Haberler ve ipuçları", "tr"), "HABERLER VE İPUÇLARI");
  assert.equal(Model.upperForLocale("Latest news", "en"), "LATEST NEWS");

  assert.equal(Model.cycleLanguage("hi", 1), "en");
  assert.equal(Model.cycleLanguage("en", -1), "hi");
  assert.equal(Model.cycleLanguage("unknown", 1), "en");
});

test("Model.js safely parses bounded JSON, decodes entities, sanitizes text, and clamps integers", () => {
  assert.equal(Model.clampInt(0, 12, 3, 30), 3);
  assert.equal(Model.clampInt("99", 12, 3, 30), 30);
  assert.equal(Model.clampInt("abc", 42, 10, 120), 42);
  assert.equal(Model.clampInt(99999, 30, 5, 1440), 1440);

  assert.equal(Model.decodeEntities("AT&amp;T &lt;tag&gt; &quot;q&quot; &#x27;a&#x27;"), "AT&T <tag> \"q\" 'a'");
  assert.equal(Model.decodeEntities("Bad &#99999999; &#xFFFFFFFF; &#xD800; &#x0007; &#x202e; ok"), "Bad      ok");
  assert.equal(Model.decodeEntities("&hasOwnProperty; &toString;"), "&hasOwnProperty; &toString;");
  assert.equal(Model.sanitizeText("Hello\u202e\n\tworld  &amp;  all"), "Hello world & all");

  assert.equal(Model.parseObject("[]"), null);
  assert.equal(Model.parseObject('"str"'), null);
  assert.equal(Model.parseObject(""), null);
  assert.equal(Model.parseObject('{"a":1}', 4), null);
  assert.deepEqual({ ...Model.parseObject('{"a":1}', 64) }, { a: 1 });

  assert.equal(Model.truncate("Hello world", 5), "Hell…");
  assert.equal(Model.truncate("😀😁😂🤣", 3), "😀😁…");
  assert.equal(Model.truncate("Short", 10), "Short");
});

test("Model.js builds news items, advisories, state, and unseen flags safely", () => {
  const feed = {
    articles: [
      null,
      { slug: "../evil", title: "Bad", published_at: "2026-12-29T12:00:00Z" },
      { slug: "older-story", title: "Older &amp; wiser", source: "LWN", published_at: "2026-12-28T10:00:00Z" },
      { slug: "newer-story", title: "Newer\u202e story", takeaway: "Key\ntakeaway", source: "Phoronix", published_at: "2026-12-29T10:00:00Z" },
    ],
  };
  const items = Model.buildItems(feed, 12);
  assert.equal(items.length, 2);
  assert.equal(items[0].slug, "newer-story");
  assert.equal(items[0].title, "Newer story");
  assert.equal(items[0].takeaway, "Key takeaway");
  assert.equal(items[0].url, "https://fosswire.org/news/newer-story");
  assert.equal(items[1].title, "Older & wiser");
  assert.equal(Model.buildItems(feed, 0).length, 0);

  const sec = {
    advisories: [
      null,
      { slug: "bad/slug", severity: "CRITICAL", cve_id: "CVE-2026-0001" },
      { slug: "low-issue", severity: "LOW", advisory_ids: ["GHSA-1234"], published_at: "2026-12-29T11:00:00Z", cvss: "bad" },
      { slug: "crit-issue", severity: "critical", cve_id: "CVE-2026-9999", product: "OpenSSH", title: "Fix\tnow", mitigation: "Upgrade", published_at: "2026-12-28T09:00:00Z", cvss: 9.8 },
    ],
  };
  const advisories = Model.buildAdvisories(sec, 10);
  assert.equal(advisories.length, 2);
  assert.equal(advisories[0].cveId, "CVE-2026-9999");
  assert.equal(advisories[0].severity, "CRITICAL");
  assert.equal(advisories[0].cvss, 9.8);
  assert.equal(advisories[0].title, "Fix now");
  assert.equal(advisories[0].summary, "Upgrade");
  assert.equal(advisories[1].cveId, "GHSA-1234");
  assert.equal(advisories[1].cvss, null);

  assert.equal(Model.hasUnseen(items, ""), true);
  assert.equal(Model.hasUnseen(items, "2026-12-29T10:00:00Z"), false);
  assert.equal(Model.hasUnseen(items, "2026-12-29T09:00:00Z"), true);
  assert.equal(Model.hasUnseen([null], ""), false);
  assert.equal(Model.hasUnseen([], ""), false);

  const serialized = Model.serializeState("TR", "2026-12-29T10:00:00Z");
  assert.deepEqual({ ...Model.parseState(serialized) }, { language: "tr", seenAt: "2026-12-29T10:00:00Z" });
  assert.deepEqual({ ...Model.parseState('{"language":"xx","seenAt":"not-a-date"}') }, { language: "", seenAt: "" });
  assert.deepEqual({ ...Model.parseState("x".repeat(Model.MAX_STATE_BYTES + 1)) }, { language: "", seenAt: "" });
});

test("QML files follow Omarchy 4.6 / Qt 6.12 safety conventions", () => {
  const qmlFiles = ["BarWidget.qml", "Panel.qml", "AboutCard.qml", "FossLogo.qml", "SiteLogo.qml"];
  for (const name of qmlFiles) {
    const src = readFileSync(join(ROOT, name), "utf8");
    if (/\bCommons\.Color\b/.test(src)) {
      assert.match(src, /^import\s+qs\.Commons$/m, `${name} missing import qs.Commons`);
      assert.match(src, /^import\s+qs\.Commons\s+as\s+Commons$/m, `${name} missing import qs.Commons as Commons`);
    }
    assert.doesNotMatch(src, /(?<![.\w$])Color\.(?:background|foreground|accent|urgent|bg|fg)\b/, `${name} has bare Color.*`);
    assert.doesNotMatch(src, /\/home\/[a-z0-9_-]+/i, `${name} has hardcoded home path`);
    assert.doesNotMatch(src, /Text\.(?:RichText|StyledText)/, `${name} must use Text.PlainText`);
  }

  const panelSrc = readFileSync(join(ROOT, "Panel.qml"), "utf8");
  assert.match(panelSrc, /i18n\.language\s*\|\|\s*i18n\.configuredLocale/);
  assert.match(panelSrc, /execDetached\(\["xdg-open",\s*"--",\s*safe\]\)/);
  assert.match(panelSrc, /Model\.safeHttpsUrl/);

  const barSrc = readFileSync(join(ROOT, "BarWidget.qml"), "utf8");
  assert.match(barSrc, /root\.vertical/);
  assert.match(barSrc, /root\.barSize/);
  assert.match(barSrc, /execDetached\(\["xdg-open",\s*"--",\s*safe\]\)/);

  const aboutSrc = readFileSync(join(ROOT, "AboutCard.qml"), "utf8");
  assert.match(aboutSrc, /isSafeHttpsUrl/);
  assert.match(aboutSrc, /decodeURIComponent/);
});
