import { mkdirSync, writeFileSync, copyFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import zh from './copy/zh-Hans.mjs'
import tw from './copy/zh-Hant.mjs'
import en from './copy/en.mjs'
import es from './copy/es.mjs'
import { scenes } from './scenes.mjs'
import { verify } from './verify.mjs'

process.chdir(fileURLToPath(new URL('.', import.meta.url)))
const origin = 'https://board.jenny.media'
const email = 'board@jenny.media'
const locales = [zh, tw, en, es]
const pages = ['', 'rules', 'support', 'privacy']
const boards = Object.keys(scenes)
const seats = ['2', '2', '2', '2 · 3 · 4 · 6', '2 · 4', '2']
const escape = text => text.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;')
const paragraphs = items => items.map(text => `<p>${escape(text)}</p>`).join('\n')
const arrow = '<span aria-hidden="true">↗</span>'

function route(lang, page = '') {
  const locale = {'zh-Hans': '', 'zh-Hant': 'zh-hant/', en: 'en/', es: 'es/'}[lang]
  return '/' + (page ? page + '/' : '') + locale
}
function header(t, page) {
  const logo = `<a class="brand" href="${route(t.lang)}">
      <img width="44" height="44" src="/assets/icon.png" alt="">${t.short}
    </a>`
  const navigation = pages.slice(1).map((key,i) =>
    `<a href="${route(t.lang,key)}"${key===page?' aria-current="page"':''}>${t.nav[i+1]}</a>`).join('')
  const languages = locales.map(l => `<a lang="${l.lang}" hreflang="${l.lang}" href="${route(l.lang,page)}"${l===t?' aria-current="page"':''}>${l.language}</a>`).join('')
  return `<a href="#main" class="skip">${t.skip}</a>
  <header><div class="wrap bar">
    ${logo}
    <nav>${navigation}</nav>
    <details class="language">
      <summary>
        <svg viewBox="0 0 24 24" width="19" height="19" aria-hidden="true" fill="none" stroke="currentColor" stroke-width="1.7">
          <circle cx="12" cy="12" r="10"/><ellipse cx="12" cy="12" rx="4.6" ry="10"/><path d="M2 12h20"/>
        </svg>
        ${t.language}
      </summary>
      <div>${languages}</div>
    </details>
  </div></header>`
}
function footer(t) {
  const links = pages.map((page,i) => `<a href="${route(t.lang,page)}">${t.nav[i]}</a>`).join('')
  return `<footer><div class="wrap">
    <div class="links">${links}</div>
    <a class="company" href="https://jenny.media/${t.directory}/apps/">${t.apps} ${arrow}</a>
    <small>© 2026 Jenny Media LLC</small>
  </div></footer>`
}
function title(t, heading, intro) {
  return `<div class="intro">
    <a class="label" href="${route(t.lang)}">${t.name}</a>
    <h1>${heading}</h1>
    <p>${escape(intro)}</p>
  </div>`
}
function contact(t, support = false) {
  const topic = support ? 'Support' : 'Privacy'
  return `<aside class="contact">
    <h2>${t.contactTitle}</h2>
    ${support ? paragraphs([t.contact]) : ''}
    <a class="cta" href="mailto:${email}?subject=Board%20Games%20%C2%B7%20${topic}">${email} ${arrow}</a>
  </aside>`
}
function trio(heading, items, ordered) {
  const tag = ordered ? 'ol' : 'ul'
  return `<section class="trio">
    <h2>${heading}</h2>
    <${tag}>${items.map(([head,text])=>`<li><h3>${head}</h3>${paragraphs([text])}</li>`).join('\n')}</${tag}>
  </section>`
}
function home(t) {
  return `<div class="hero">
    <div class="copy">
      <p class="label">iPhone &amp; iPad · iOS 17+</p>
      <h1>${t.tagline[0]} <em>${t.tagline[1]}</em></h1>
      <p class="lead">${escape(t.intro)}</p>
      <div class="actions">
        <a class="cta" href="${route(t.lang,'rules')}">${t.guide} <span aria-hidden="true">→</span></a>
        <a href="${route(t.lang,'support')}#nearby">${t.help}</a>
      </div>
    </div>
    <div class="stage">
      <div class="wood" aria-hidden="true"><i></i><i></i><i></i><i></i><i></i><i></i></div>
      <div class="phone"><img src="/assets/board-home-${t.lang}.png" alt="${t.screenshot}" width="1170" height="2532" fetchpriority="high"></div>
    </div>
  </div>
  <section class="shelf">
    <h2>${t.games}</h2>
    <div class="collection">
      ${boards.map((key,i) => `<a href="${route(t.lang,'rules')}#${key}">
        <img src="/assets/${key}.svg" width="360" height="240" alt="">
        <h3>${t.boards[i][0]} ${arrow}</h3>
        <p>${t.boards[i][1]}</p>
      </a>`).join('\n')}
    </div>
  </section>
  ${trio(t.accessTitle,t.access,false)}`
}
function rules(t) {
  return `${title(t,t.ruleTitle,t.ruleIntro)}
  <div class="jump">${boards.map((key,i)=>`<a href="#${key}">${t.boards[i][0]}</a>`).join('')}</div>
  ${boards.map((key,i)=>{
    const [name, goal, caption, ...body] = t.boards[i]
    return `<section id="${key}" class="rule">
      <figure>
        <img src="/assets/${key}.svg" width="360" height="240" alt="">
        <figcaption>${caption}</figcaption>
      </figure>
      <div>
        <div class="label">${seats[i]} ${t.players}</div>
        <h2>${name}</h2>
        <h3>${goal}</h3>
        ${paragraphs(body)}
        <a class="back" href="#main">↑ ${t.ruleTitle}</a>
      </div>
    </section>`
  }).join('\n')}`
}
function support(t) {
  return `<div id="nearby">${title(t,t.supportTitle,t.supportIntro)}
    ${trio(t.joinTitle,t.join,true)}
  </div>
  <div class="answers">
    ${t.questions.map(([question,answer])=>`<details><summary>${question}</summary>${paragraphs([answer])}</details>`).join('\n')}
  </div>
  ${trio(t.accessTitle,t.access,false)}
  ${contact(t,true)}`
}
function privacy(t) {
  return `<article>${title(t,t.privacyTitle,t.privacyIntro)}
    <time datetime="2026-12-20">${t.updated}</time>
    ${t.privacy.map(([head,text])=>`<section><h2>${head}</h2>${paragraphs([text])}</section>`).join('\n')}
    ${contact(t)}
  </article>`
}
function html(t, page, i) {
  const pageTitle = i === 0 ? t.name : [null,t.ruleTitle,t.supportTitle,t.privacyTitle][i]+' · '+t.name
  const desc = escape([t.intro,t.ruleIntro,t.supportIntro,t.privacyIntro][i])
  const url = origin + route(t.lang,page)
  return `<!doctype html>
<html lang="${t.lang}">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width,initial-scale=1">
  <meta name="theme-color" content="#fcf9f1">
  <title>${pageTitle}</title>
  <meta name="description" content="${desc}">
  <meta property="og:title" content="${pageTitle}">
  <meta property="og:description" content="${desc}">
  <meta property="og:type" content="website">
  <meta property="og:url" content="${url}">
  <meta property="og:image" content="${origin}/assets/icon.png">
  <link rel="icon" href="/assets/icon.png">
  <link rel="apple-touch-icon" href="/assets/icon.png">
  <link rel="canonical" href="${url}">
  ${[...locales,{lang:'x-default'}].map(l => `<link rel="alternate" hreflang="${l.lang}" href="${origin}${route(l.lang==='x-default'?'zh-Hans':l.lang,page)}">`).join('\n  ')}
  <link rel="stylesheet" href="/assets/site.css">
</head>
<body>
  ${header(t,page)}
  <main id="main" class="wrap ${page || 'home'}">
    ${[home,rules,support,privacy][i](t)}
  </main>
  ${footer(t)}
</body>
</html>
`
}

const paths = []
mkdirSync('public/assets', {recursive:true})
for(const item of ['icon.png','site.css',...locales.map(l=>'board-home-'+l.lang+'.png')]){
  copyFileSync('assets/'+item, 'public/assets/'+item)
}
for(const [key,svg] of Object.entries(scenes)) writeFileSync('public/assets/'+key+'.svg',svg+'\n')
for(const locale of locales) pages.forEach((page, i)=>{
  const path = route(locale.lang,page)
  paths.push(path)
  mkdirSync('public'+path,{recursive:true})
  writeFileSync('public'+path+'index.html',html(locale,page,i))
})
writeFileSync('public/robots.txt', `User-agent: *\nAllow: /\nSitemap: ${origin}/sitemap.xml\n`)
writeFileSync('public/sitemap.xml', `<?xml version="1.0" encoding="UTF-8"?>
<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
${paths.map(path=>`  <url><loc>${origin}${path}</loc></url>`).join('\n')}
</urlset>\n`)
verify(origin, paths, email)
