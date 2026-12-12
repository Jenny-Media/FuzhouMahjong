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

for (const setting of ['defaultFontSize=24', 'minimumFontSize=24', 'minimumFontSize=32']) {
  test(setting + ' keeps homepage text clear of controls', t => checkLargeText(t, setting));
}

async function checkLargeText(t, setting) {
  const large = await chromium.launch({ args: ['--blink-settings=' + setting] });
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
          badge: overlaps(title.getBoundingClientRect(), box('.app-store-badge img')),
          platform: overlaps(title.getBoundingClientRect(), box('.availability')),
          rules: Array.from(document.querySelectorAll('.variant-links a')).some(a => a.scrollWidth > a.clientWidth),
        };
      });
      assert.deepEqual(collisions, { brand: false, badge: false, platform: false, rules: false }, locale + ' at ' + width);
    }
  }
}

test('long Spanish headings fit on narrow screens and with larger default text', async t => {
  for (const [width, size] of [[320, 16], [390, 20]]) {
    const engine = await chromium.launch({ args: ['--blink-settings=defaultFontSize=' + size] });
    try {
      const page = await engine.newPage({ baseURL, viewport: { width, height: 844 } });
      await page.goto('/rules/american/es/');
      assert.equal(await page.locator('h1').evaluate(h => h.scrollWidth <= h.clientWidth), true);
      assert.equal(await page.evaluate(() => document.documentElement.scrollWidth), width);
    } finally {
      await engine.close();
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

test('switching before the picker script arrives keeps the query and current section', async t => {
  const page = await openPage(t, { reducedMotion: 'reduce' });
  let release;
  const ready = new Promise(resolve => { release = resolve; });
  await page.route('**/language.js', async route => { await ready; await route.continue(); }, { times: 1 });
  try {
    await page.goto('/en/?ref=test&ref=two', { waitUntil: 'commit' });
    await page.locator('nav a[href="#pricing"]').click();
    await page.locator('.language-fallback summary').click();
    await page.locator('.language-fallback a[lang="es"]').click();
    await page.waitForURL(url => url.pathname === '/es/');
    assert.equal(page.url(), baseURL + '/es/?ref=test&ref=two#pricing');
    assert.equal(await page.locator('section:target').getAttribute('id'), 'pricing');
  } finally {
    release();
  }
});

test('a menu opened during load keeps the query and follows section changes', async t => {
  const page = await openPage(t, { reducedMotion: 'reduce' });
  let release;
  const ready = new Promise(resolve => { release = resolve; });
  await page.route('**/language.js', async route => { await ready; await route.continue(); }, { times: 1 });
  await page.goto('/en/?ref=test#play', { waitUntil: 'commit' });
  const summary = page.locator('.language-fallback summary');
  await summary.click();
  release();
  await page.waitForLoadState('load');
  const spanish = page.locator('.language-fallback a[lang="es"]');
  assert.ok(await summary.evaluate(el => document.activeElement === el));
  assert.ok(await spanish.evaluate(el => {
    const rect = el.getBoundingClientRect();
    return rect.top >= 0 && rect.bottom <= innerHeight;
  }));
  assert.equal(await spanish.evaluate(a => a.search + a.hash), '?ref=test#play');
  await page.locator('nav a[href="#pricing"]').click();
  await spanish.click();
  await page.waitForURL('/es/?ref=test#pricing');
  assert.equal(await page.locator('section:target').getAttribute('id'), 'pricing');
});

test('a stopped language switch can be retried with the same option', async t => {
  const page = await openPage(t);
  await page.goto('/support/en/');
  const picker = page.locator('.language-select');
  const cdp = await page.context().newCDPSession(page);
  await page.route('**/support/es/', async route => {
    await cdp.send('Page.stopLoading');
    await route.abort();
  }, { times: 1 });
  const stopped = page.waitForEvent('requestfailed', request => request.url().endsWith('/support/es/'));
  await picker.selectOption('/support/es/');
  await stopped;
  assert.equal(await picker.inputValue(), '/support/en/');
  await picker.selectOption('/support/es/');
  await page.waitForURL('/support/es/');
  assert.equal(await picker.inputValue(), '/support/es/');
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

test('the loading poster stays behind native controls even when paused before the first frame', async t => {
  const page = await openPage(t, { reducedMotion: 'no-preference' });
  let release;
  const ready = new Promise(resolve => { release = resolve; });
  await page.route('**/*.mp4', async route => { await ready; await route.continue(); });
  try {
    await page.goto('/en/', { waitUntil: 'domcontentloaded' });
    const video = page.locator('video');
    await page.waitForFunction(() => !document.querySelector('video').paused);
    for (const pause of [false, true]) {
      if (pause) await video.evaluate(v => v.pause());
      assert.ok(await video.evaluate(v => v.controls && !v.inert && v.muted &&
        v.readyState === 0 && getComputedStyle(v).backgroundImage.includes(v.poster)));
    }
  } finally {
    release();
  }
  await page.waitForFunction(() => document.querySelector('video').readyState >= 2);
  assert.ok(await page.locator('video').evaluate(v => v.paused && v.currentTime === 0 && v.muted));
});

test('a failed video keeps its poster and can be retried in place', async t => {
  const page = await openPage(t, { reducedMotion: 'no-preference' });
  await page.route('**/*.mp4', route => route.fulfill({ status: 503 }), { times: 1 });
  await page.goto('/en/');
  const retry = page.getByRole('button', { name: 'Retry video' });
  await retry.waitFor();
  assert.ok(await retry.evaluate(button => {
    const video = document.querySelector('video');
    return video.inert && getComputedStyle(button.parentElement).backgroundImage.includes(video.poster);
  }));
  await retry.click();
  await page.waitForFunction(() => document.querySelector('video').currentTime > 0);
  assert.ok(await retry.isHidden());
  assert.equal(await page.locator('video').evaluate(v => v.muted && v.loop && !v.paused), true);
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
