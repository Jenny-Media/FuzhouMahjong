// With Playwright and its Chromium browser installed, serve the site in one terminal:
//   python3 -m http.server 8000 --bind 127.0.0.1 --directory website
// In another, run: node --test website/.tests/site.test.cjs
const { test, before, after } = require('node:test');
const assert = require('node:assert/strict');
const { chromium } = require('playwright');

const baseURL = 'http://127.0.0.1:' + (process.env.SITE_PORT || 8000);
let browser;
before(async () => { browser = await chromium.launch(); });
after(async () => { await browser?.close(); });

async function openPage(t, options = {}) {
  const page = await browser.newPage({ baseURL, ...options });
  t.after(() => page.close());
  page.setDefaultTimeout(5000);
  return page;
}

test('large text leaves room for the picker and App Store badge', async t => {
  const large = await chromium.launch({ args: ['--blink-settings=defaultFontSize=24'] });
  t.after(() => large.close());
  const page = await large.newPage({ baseURL, reducedMotion: 'reduce' });
  for (const locale of ['/en/', '/es/']) {
    await page.goto(locale);
    for (const width of [320, 360, 390]) {
      await page.setViewportSize({ width, height: 844 });
      const collisions = await page.evaluate(() => {
        const box = selector => document.querySelector(selector).getBoundingClientRect();
        const overlaps = (a, b) => a.right > b.left && a.left < b.right && a.bottom > b.top && a.top < b.bottom;
        const title = document.createRange();
        title.selectNodeContents(document.querySelector('h1'));
        return {
          brand: overlaps(box('.brand span'), box('.language-select')),
          title: overlaps(title.getBoundingClientRect(), box('.app-store-badge img')),
        };
      });
      assert.deepEqual(collisions, { brand: false, title: false }, locale + ' at ' + width);
    }
  }
});

test('language links work when the script cannot load', async t => {
  const page = await openPage(t);
  await page.route('**/language.js', route => route.abort());
  for (const path of ['/support/', '/rules/riichi/']) {
    await page.goto(path + 'en/');
    assert.equal(await page.locator('.language-select').isVisible(), false);
    await page.locator('.language-fallback summary').click();
    await page.locator('.language-fallback a[lang="es"]').click();
    await page.waitForURL(path + 'es/');
    assert.equal(await page.locator('html').getAttribute('lang'), 'es');
  }
});

test('each privacy anchor survives a switch to Simplified Chinese', async t => {
  const page = await openPage(t);
  for (const id of ['device', 'nearby', 'purchases', 'deletion', 'site', 'contact']) {
    await page.goto('/privacy/en/?ref=test#' + id);
    await page.locator('.language-select').selectOption('/privacy/');
    await page.waitForURL('/privacy/?ref=test#' + id);
    assert.equal(await page.locator('section:target').count(), 1, id);
  }
});

test('a pause before the first frame survives delayed player setup', async t => {
  const page = await openPage(t, { reducedMotion: 'no-preference' });
  let release;
  const ready = new Promise(resolve => { release = resolve; });
  await page.route('**/promo.js', async route => { await ready; await route.continue(); });
  await page.goto('/en/', { waitUntil: 'commit' });
  const player = page.locator('video');
  await player.evaluate(video => new Promise(resolve => {
    video.addEventListener('pause', () => resolve(), { once: true });
    video.play().catch(() => {}); // The immediate pause cancels the play promise.
    video.pause();
  }));
  release();
  await page.waitForLoadState('load');
  // Let the first visibility observer and any queued playback run.
  await page.evaluate(() => new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve))));
  assert.equal(await player.evaluate(v => v.loop && v.paused), true);
});

test('without JavaScript, reduced-motion playback defaults to a single play', async t => {
  const page = await openPage(t, { javaScriptEnabled: false, reducedMotion: 'reduce' });
  for (const path of ['/', '/zh-hant/', '/en/', '/es/']) {
    await page.goto(path);
    const video = page.locator('video');
    assert.equal(await video.evaluate(v => v.controls && v.paused && !v.loop), true, path);
  }
});
