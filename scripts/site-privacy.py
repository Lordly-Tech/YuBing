"""Render standalone policy pages from the two app localizations."""
from datetime import datetime
from html import escape
from pathlib import Path
import json
import re
import sys

ROOT = Path(__file__).resolve().parents[1]


def render(locale):
    path = ROOT / 'apple' / 'Resources' / f'{locale}.lproj' / 'Localizable.strings'
    source = path.read_text(encoding='utf-8')
    entries = re.findall(r'^"ui\.privacy\.([\w.]+)" = (".*");$', source, re.M)
    strings = {key: escape(json.loads(value)) for key, value in entries}
    sections = [key[:-6] for key in strings if key.endswith('.title')]
    if len(entries) != len(strings) or not sections:
        raise ValueError(f'Duplicate or missing privacy strings in {locale}')
    email = '2833127269@qq.com'
    def localized(key):
        match = re.search(r'^"' + re.escape(key) + r'" = (".*");$', source, re.M)
        return escape(json.loads(match[1]))
    content = '\n'.join(
        f'      <section><h2>{strings[key + ".title"]}</h2><p>{strings[key + ".body"]}</p></section>'
        for key in sections
    )
    en = locale == 'en'
    prefix, separator, date_text = strings['date'].partition(' ')
    if not separator:
        raise ValueError(f'Missing privacy policy date in {locale}')
    date_format = '%B %d, %Y' if en else '%Y 年 %m 月 %d 日'
    iso_date = datetime.strptime(date_text, date_format).date().isoformat()
    other = 'privacy.html' if en else 'privacy-en.html'
    brand = 'YuBing' if en else '鱼饼'
    return f'''<!doctype html>
<html lang="{locale}">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width,initial-scale=1">
  <meta name="color-scheme" content="dark">
  <title>{strings['title']} · {brand}</title>
  <link rel="icon" href="assets/icon.png">
  <link rel="stylesheet" href="site.css">
</head>
<body class="policy">
  <header class="wrap mast">
    <a class="brand" href="index.html"><img src="assets/icon.png" width="36" height="36" alt="">{brand}</a>
    <a class="text-link" href="{other}" lang="{'zh-Hans' if en else 'en'}">{'简体中文' if en else 'English'}</a>
  </header>
  <main>
    <article>
      <h1>{strings['title']}</h1>
      <p class="date">{prefix} <time datetime="{iso_date}">{date_text}</time></p>
      <p class="intro">{strings['intro']}</p>
{content}
      <a class="capsule contact" href="mailto:{email}">{localized('ui.about.contact')}</a>
      <a class="text-link" href="index.html">← {'YuBing home' if en else '返回鱼饼首页'}</a>
    </article>
  </main>
  <footer class="wrap"><span>{localized('ui.legal.copyright')}</span></footer>
</body>
</html>
'''


if __name__ == '__main__':
    for locale, filename in [('zh-Hans', 'privacy.html'), ('en', 'privacy-en.html')]:
        output = ROOT / 'website' / filename
        page = render(locale)
        if '--check' in sys.argv:
            if output.read_text(encoding='utf-8') != page:
                sys.exit(f'Regenerate {filename} with python scripts/site-privacy.py')
        else:
            output.write_text(page, encoding='utf-8', newline='\n')
