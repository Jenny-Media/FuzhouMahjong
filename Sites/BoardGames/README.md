# 同桌棋院 · Board Games site

This Vercel project serves [board.jenny.media](https://board.jenny.media/).
Use `Sites/BoardGames` as the project root, the Other framework preset and
the build settings in `vercel.json`. The site is self-contained, needs no
install or secrets and publishes only `public/`.

Run `node build.mjs` from this directory. Node builds and checks all
16 pages, local links, language alternates, targets, illustration references,
capture dimensions, prices, contact links and sitemap entries. An error
stops the build. For a local preview, run
`python3 -m http.server 8000 --bind 127.0.0.1 --directory public`.
Change the source files and rebuild to update the generated pages.

| Language | Home | Rules | Help | Privacy |
| --- | --- | --- | --- | --- |
| 简体中文 | `/` | `/rules/` | `/support/` | `/privacy/` |
| 繁體中文 | `/zh-hant/` | `/rules/zh-hant/` | `/support/zh-hant/` | `/privacy/zh-hant/` |
| English | `/en/` | `/rules/en/` | `/support/en/` | `/privacy/en/` |
| Español | `/es/` | `/rules/es/` | `/support/es/` | `/privacy/es/` |

- Edit one file per language in `copy/`. Keep the support and privacy
  paths synchronized with the app’s `BoardWebsite` enum. The Spanish
  footer identifies the English Jenny Media catalog as its destination.
- The icon is the Board Games app icon preview. The four phone captures
  come from the room-first iPhone 17e run on iOS 27.3,
  December 25, 2026. The language fixtures use fictional nicknames. The page frames each unchanged capture below the
  simulator status bar. To refresh, use the localized `six-home-*`
  test attachments from GoFlowTests/testLocalizedShelfAndGoRules. Check for sensitive details before replacing assets.
- The six instructional SVG drawings are defined in `scenes.mjs` and
  described in localized captions. Check rules against `Games/Board` and
  pricing against the Board Games catalog whenever they change.
- Before publishing, check the contact address in `build.mjs`, review
  data practices against the release build and deployed services, and
  test language switching, FAQ expansion and links on a phone and tablet.
