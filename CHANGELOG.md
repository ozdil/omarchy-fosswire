# Changelog

## 1.5.0 (2026-12-29)

- Omarchy 4.6 / Qt 6.12 compatibility: live language switching via `Commons.I18n.language`
  (falling back to `configuredLocale`), theme-safe dim text opacity for both dark and light
  themes, `Commons.Color.foreground` default for `FossLogo`, `root.barSize` clamping on
  vertical bars, and full `barWidget.schema` definitions for all inline settings.
- Security hardening: strict HTTPS URL validation (host allowlist for `fosswire.org` in the
  bar/panel and RFC hostname/port/control-character checks in `AboutCard.qml`), `--` argument
  separators for `xdg-open` and `curl`, `curl --proto =https` with bounded `--max-filesize`,
  bounded JSON parsing, slug validation, safe HTML entity decoding (`String.fromCodePoint`
  bounds + bidi/control character stripping), atomic state writes with queued saves, and
  absolute-path validation for `XDG_STATE_HOME` / `HOME`.
- UI & localization polish: added missing `coffee` label and loading/empty/error/stale state
  messages for both News and CVE Radar views across all 17 languages, Arabic LTR isolation
  (`\u2066...\u2069`) for Latin tokens/CVE IDs/URLs/times, Turkish/Azeri locale-aware
  uppercasing, scrollbars and overflow-safe layouts across header/footer/About card,
  CVE row scroll-into-view, and keyboard shortcut guards while the About card is open.
- Added Node.js built-in test suite (`tests/model.test.mjs`) and GitHub Actions CI workflow
  (`.github/workflows/ci.yml`).

## 1.4.0 (2026-10-27)

- fosswire.org is English only since 2026-10-26: the news is shown in English and links open
  the plain article pages. The panel's own labels keep their 17 languages.
- CVE Radar view (`c`): the latest advisories by severity, from `/api/v1/security.json`.
- The plugin no longer asks for the translation files the site stopped publishing.

## 1.3.2 (2026-10-16)

- The panel header shows the fosswire.org logo as the site draws it (white F on the blue tile).
- The info, language and refresh buttons share one size and sit on one line.

## 1.3.1 (2026-10-16)

- About card (󰋽 button or `a`): version, developer and license read from `manifest.json`,
  with links to the source code, GitHub Sponsors and Buy Me a Coffee.
- The plugin opens in the PC's own language (LANGUAGE, LC_ALL, LC_MESSAGES, LANG) in all 17
  site languages, English otherwise.

## 1.2.1 (2026-10-16)

- The bar logo is sized like the bar's other glyphs.

## 1.2.0 (2026-10-16)

- The bar shows the fosswire.org logo instead of text.

## 1.1.0 (2026-10-16)

- Compact bar mark that takes the accent color when there are unseen stories; headline in the tooltip.

## 1.0.0 (2026-10-16)

- First release: latest fosswire.org headlines in the Omarchy top bar and panel, in 17 languages.

## Install

```sh
omarchy plugin add https://github.com/ozdil/omarchy-fosswire.git --enable
```
