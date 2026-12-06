#!/usr/bin/env python3
"""Render the static, localized Rules library with Python 3.11 or later."""

import argparse
from html import escape
from pathlib import Path
import re
import tomllib
from urllib.parse import urlsplit

SOURCE = Path(__file__).resolve().parent
SITE = SOURCE.parent
ORIGIN = 'https://mj.jenny.media'
LOCALES = {
    'zh-Hans': ('', '简体中文'),
    'zh-Hant': ('zh-hant/', '繁體中文'),
    'en': ('en/', 'English'),
    'es': ('es/', 'Español'),
}
PROFILE_FILES = ('main', 'china', 'world')
SECTIONS = ('basics', 'scoring', 'comparison', 'examples', 'sources')
FIELDS = {'name', 'summary', 'play', 'score', 'table', 'example_title', 'example'}
COPY = {
    'zh-Hans': {
        'brand': '同桌麻将·福州', 'rules': '麻将规则', 'support': '支持', 'privacy': '隐私政策',
        'skip': '跳到正文', 'nav': '主导航', 'languages': '页面语言', 'outline': '本页目录', 'footer': '页脚',
        'headings': ('基本玩法', '胡牌与计分', '开局前先确认', '牌例', '参考资料'),
        'walkthrough': '打一局看看',
        'scope': '本页按所列版本介绍规则，供线下牌局参考。同桌麻将目前可玩福州麻将。',
        'edition': '参考版本', 'guides': ('常见玩法与竞赛规则', '中国地方玩法', '其他地区与俱乐部玩法'),
        'association': '协会或规则制定方发布', 'tournament': '主办方发布的赛事规则',
        'platform': '平台发布的玩法说明', 'community': '社区整理的参考资料',
        'publisher': '规则书作者或发行方的资料', 'paid': '出版方说明；完整规则书或牌型卡需另购',
    },
    'zh-Hant': {
        'brand': '同桌麻將·福州', 'rules': '麻將規則', 'support': '支援', 'privacy': '隱私權政策',
        'skip': '跳到正文', 'nav': '主導覽', 'languages': '頁面語言', 'outline': '本頁目錄', 'footer': '頁尾',
        'headings': ('基本玩法', '胡牌與計分', '開打前先確認', '牌例', '參考資料'),
        'walkthrough': '一局牌怎麼打',
        'scope': '本頁依所列版本介紹規則，供實體牌桌參考。同桌麻將目前可玩福州麻將。',
        'edition': '參考版本', 'guides': ('常見玩法與競賽規則', '中國地方玩法', '其他地區與俱樂部玩法'),
        'association': '協會或規則制定方發布', 'tournament': '主辦單位發布的賽事規則',
        'platform': '遊戲平台發布的玩法說明', 'community': '社群整理的參考資料',
        'publisher': '規則書作者或發行方的資料', 'paid': '出版方說明；完整規則書或牌型卡須另購',
    },
    'en': {
        'brand': 'Fuzhou Mahjong', 'rules': 'Mahjong Rules', 'support': 'Support', 'privacy': 'Privacy Policy',
        'skip': 'Skip to content', 'nav': 'Main navigation', 'languages': 'Page language', 'outline': 'On this page', 'footer': 'Footer',
        'headings': ('How to play', 'Winning and scoring', 'What to agree before play', 'Worked examples', 'References'),
        'walkthrough': 'Play a full hand',
        'scope': 'This guide covers the edition below for play at your own table. The app currently offers Fuzhou Mahjong.',
        'edition': 'Reference edition', 'guides': ('Common variants and competition rules', 'Regional Chinese variants', 'Other regional and club variants'),
        'association': 'Published by the association or rules author', 'tournament': 'Tournament rules from the organizer',
        'platform': 'Rules published by the game operator', 'community': 'Community reference',
        'publisher': 'Reference from the rulebook author or publisher', 'paid': 'Publisher information. The full rulebook or hand card is sold separately',
    },
    'es': {
        'brand': 'Mahjong de Fuzhou', 'rules': 'Reglas del mahjong', 'support': 'Ayuda', 'privacy': 'Política de privacidad',
        'skip': 'Saltar al contenido', 'nav': 'Navegación principal', 'languages': 'Idioma de la página', 'outline': 'En esta página', 'footer': 'Pie de página',
        'headings': ('Cómo se juega', 'Cómo ganar y puntuar', 'Qué acordar antes de jugar', 'Ejemplos', 'Referencias'),
        'walkthrough': 'Juega una mano completa',
        'scope': 'Esta guía explica la edición indicada para partidas de mesa. En la app puedes jugar al mahjong de Fuzhou.',
        'edition': 'Edición de referencia', 'guides': ('Modalidades habituales y reglamentos de competición', 'Modalidades regionales de China', 'Otras modalidades regionales y de club'),
        'association': 'Publicado por la asociación o el autor del reglamento', 'tournament': 'Reglamento del organizador del torneo',
        'platform': 'Reglas publicadas por la plataforma de juego', 'community': 'Referencia elaborada por la comunidad',
        'publisher': 'Referencia del autor o editor del reglamento', 'paid': 'Información del editor. El reglamento completo o la tarjeta de manos se venden por separado',
    },
}


def route(slug, locale):
    directory = f'{slug}/' if slug else ''
    return f'/rules/{directory}{LOCALES[locale][0]}'


def load_profiles():
    groups = []
    seen = {'fuzhou'}
    for group in PROFILE_FILES:
        profiles = tomllib.loads((SOURCE / 'profiles' / f'{group}.toml').read_text(encoding='utf-8'))
        for slug, profile in profiles.items():
            if slug in seen or not re.fullmatch(r'[a-z0-9]+(?:-[a-z0-9]+)*', slug):
                raise ValueError(f'Invalid or duplicate profile slug: {slug}')
            seen.add(slug)
            fields = {*LOCALES, 'references', 'edition'}
            if profile.keys() - {'walkthrough'} != fields:
                raise ValueError(f'Incomplete profile: {slug}')
            for locale in LOCALES:
                localized = profile[locale]
                if set(localized) != FIELDS or not all(isinstance(value, str) and value.strip() for value in localized.values()):
                    raise ValueError(f'Incomplete translation: {slug} ({locale})')
            if 'walkthrough' in profile:
                validate_walkthrough(slug, profile['walkthrough'])
            if not profile['edition'].strip() or not profile['references']:
                raise ValueError(f'Missing edition or references: {slug}')
            for ref in profile['references']:
                if (urlsplit(ref['url']).scheme != 'https' or not urlsplit(ref['url']).netloc
                        or ref['kind'] not in COPY['en'] or not ref['title'].strip()):
                    raise ValueError(f'Invalid reference: {slug}: {ref}')
        if not profiles:
            raise ValueError(f'Empty catalog group: {group}')
        groups.append(profiles)
    return groups


def validate_walkthrough(slug, walkthrough):
    if not isinstance(walkthrough, dict) or walkthrough.keys() != LOCALES.keys():
        raise ValueError(f'Incomplete walkthrough: {slug}')
    for locale, steps in walkthrough.items():
        if not isinstance(steps, list) or not steps or any(
            not isinstance(step, dict) or step.keys() != {'title', 'text'}
            or not all(isinstance(value, str) and value.strip() for value in step.values())
            for step in steps
        ):
            raise ValueError(f'Invalid walkthrough steps: {slug} ({locale})')
    if len({len(steps) for steps in walkthrough.values()}) != 1:
        raise ValueError(f'Mismatched walkthrough step counts: {slug}')


def languages(slug, locale):
    links = []
    for lang, (_, name) in LOCALES.items():
        current = ' aria-current="page"' if lang == locale else ''
        links.append(f'        <a href="{route(slug, lang)}" lang="{lang}" hreflang="{lang}"{current}>{name}</a>')
    return '\n'.join(links)


def alternate_links(slug):
    alternates = [(lang, route(slug, lang)) for lang in LOCALES]
    alternates.append(('x-default', route(slug, 'zh-Hans')))
    return '\n'.join(f'  <link rel="alternate" hreflang="{lang}" href="{ORIGIN}{path}">' for lang, path in alternates)


def walkthrough_section(steps, heading):
    items = '\n'.join(
        f"""          <li>
            <h3>{escape(step['title'])}</h3>
            <p>{escape(step['text'])}</p>
          </li>"""
        for step in steps
    )
    return f"""      <section id="walkthrough">
        <h2>{heading}</h2>
        <ol class="rules-list rules-walkthrough">
{items}
        </ol>
      </section>
"""


def guide(slug, profile, locale):
    copy = COPY[locale]
    local = {key: escape(value) for key, value in profile[locale].items()}
    labels = dict(zip(SECTIONS, copy['headings'], strict=True))
    walkthrough = ''
    if 'walkthrough' in profile:
        sources_label = labels.pop('sources')
        labels['walkthrough'] = copy['walkthrough']
        labels['sources'] = sources_label
        walkthrough = walkthrough_section(profile['walkthrough'][locale], copy['walkthrough'])
    outline = '\n'.join(f'      <a href="#{key}">{label}</a>' for key, label in labels.items())
    refs = []
    for ref in profile['references']:
        href, title, lang = (escape(ref[key]) for key in ('url', 'title', 'lang'))
        refs.append(f'          <li><a href="{href}" hreflang="{lang}">{title}</a><p>{copy[ref["kind"]]}.</p></li>')
    references = '\n'.join(refs)
    directory = route('', locale)
    support = f'/support/{LOCALES[locale][0]}'
    privacy = f'/privacy/{LOCALES[locale][0]}'
    edition = escape(profile['edition'])
    return f'''<!doctype html>
<!-- Generated by website/.rules-source/build.py. Edit the matching profile data. -->
<html lang="{locale}">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>{local['name']} | {copy['rules']}</title>
  <meta name="description" content="{local['summary']}">
  <meta name="theme-color" content="#101d17">
  <link rel="canonical" href="{ORIGIN}{route(slug, locale)}">
{alternate_links(slug)}
  <link rel="icon" type="image/png" href="/assets/icon.png">
  <link rel="stylesheet" href="/site.css">
</head>
<body>
  <a class="skip-link" href="#main">{copy['skip']}</a>
  <header class="site-header">
    <div class="wrap header-inner">
      <a class="brand" href="/">
        <img src="/assets/icon.png" width="42" height="42" alt=""><span>{copy['brand']}</span>
      </a>
      <nav aria-label="{copy['nav']}">
        <a href="{directory}" aria-current="location">{copy['rules']}</a>
        <a href="{support}">{copy['support']}</a>
      </nav>
    </div>
  </header>

  <main class="wrap article-wrap rules-wrap" id="main">
    <div class="article-header">
      <a class="rules-back" href="{directory}"><span aria-hidden="true">←</span> {copy['rules']}</a>
      <h1>{local['name']}</h1>
      <p>{local['summary']}</p>
      <p>{copy['scope']} <a class="rule-reference" href="#sources">{copy['edition']}</a> · {edition}</p>
      <nav aria-label="{copy['languages']}">
{languages(slug, locale)}
      </nav>
    </div>
    <nav class="rules-outline" aria-label="{copy['outline']}">
{outline}
    </nav>
    <article class="article rules-article">
      <section id="basics">
        <h2>{labels['basics']}</h2>
        <p>{local['play']}</p>
      </section>
      <section id="scoring">
        <h2>{labels['scoring']}</h2>
        <p>{local['score']}</p>
      </section>
      <section id="comparison">
        <h2>{labels['comparison']}</h2>
        <p>{local['table']}</p>
      </section>
      <section id="examples">
        <h2>{labels['examples']}</h2>
        <div class="rules-example">
          <h3>{local['example_title']}</h3>
          <p>{local['example']}</p>
        </div>
      </section>
{walkthrough}      <section id="sources">
        <h2>{labels['sources']}</h2>
        <ul class="rules-list rules-sources">
{references}
        </ul>
      </section>
    </article>
  </main>

  <footer class="site-footer">
    <div class="wrap footer-inner">
      <span>{copy['brand']}</span>
      <nav aria-label="{copy['footer']}">
        <a href="{directory}" aria-current="location">{copy['rules']}</a>
        <a href="{support}">{copy['support']}</a>
        <a href="{privacy}">{copy['privacy']}</a>
      </nav>
    </div>
  </footer>
</body>
</html>
'''


def catalog_sections(groups, locale):
    blocks = []
    for group, heading in zip(groups, COPY[locale]['guides'], strict=True):
        cards = []
        for slug, profile in group.items():
            title = escape(profile[locale]['name'])
            summary = escape(profile[locale]['summary'])
            cards.append(f'''        <a class="rules-card" href="{route(slug, locale)}">
          <h3>{title} <span aria-hidden="true">→</span></h3>
          <p>{summary}</p>
        </a>''')
        card_markup = '\n'.join(cards)
        blocks.append(f'''    <section class="rules-catalog">
      <h2>{heading}</h2>
      <div class="rules-directory">
{card_markup}
      </div>
    </section>''')
    return '\n'.join(blocks)


def replace_block(document, name, replacement):
    opening = f'<!-- generated:{name} -->'
    closing = f'<!-- /generated:{name} -->'
    before, begin, tail = document.partition(opening)
    _, end, after = tail.partition(closing)
    if not begin or not end:
        raise ValueError(f'Missing generation markers for {name}')
    indent = before.rsplit('\n', 1)[-1]
    return f'{before}{opening}\n{replacement}\n{indent}{closing}{after}'


def build(groups):
    files = {}
    routes = []
    for locale in LOCALES:
        index = SITE / route('', locale).strip('/') / 'index.html'
        markup = index.read_text(encoding='utf-8')
        files[index] = replace_block(markup, 'directory', catalog_sections(groups, locale))
        for group in groups:
            for slug, profile in group.items():
                path = route(slug, locale)
                routes.append(path)
                files[SITE / path.strip('/') / 'index.html'] = guide(slug, profile, locale)
    sitemap = SITE / 'sitemap.xml'
    entries = '\n'.join(f'  <url><loc>{ORIGIN}{path}</loc></url>' for path in sorted(routes))
    files[sitemap] = replace_block(sitemap.read_text(encoding='utf-8'), 'variants', entries)
    return files


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check', action='store_true', help='report stale generated pages')
    args = parser.parse_args()
    groups = load_profiles()
    files = build(groups)
    stale = [path for path, content in files.items()
             if not path.exists() or path.read_text(encoding='utf-8') != content]
    if args.check:
        if stale:
            parser.exit(1, 'Outdated Rules pages: ' + ', '.join(str(path.relative_to(SITE)) for path in stale) + '\n')
    else:
        for path in stale:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(files[path], encoding='utf-8')
    print(f'{sum(map(len, groups))} profiles × {len(LOCALES)} languages. {len(files)} generated files checked.')


if __name__ == '__main__':
    main()
