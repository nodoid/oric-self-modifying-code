#!/usr/bin/env python3
"""Render each series README as a styled HTML page in HTML/.

The Markdown stays the source of truth.  The pages are laid out for the site
stylesheet atj.css (copied from the Downloads folder) plus oric.css, which adds
the banner and the article typography on top of it.

Inter-article links such as ``../02-operands`` are rewritten to the generated
page names so the series can be read locally as well as on the website.

Usage: python3 tools/md2html.py
"""

import pathlib
import re

import markdown

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "HTML"

TEMPLATE = """<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8"/>
<meta name="viewport" content="width=device-width, initial-scale=1"/>
<title>{title} | Self-Modifying Code on the Oric</title>
<meta name="author" content="Paul F. Johnson"/>
<meta name="description" content="{title} - part of the Self-Modifying Code on the Oric series."/>
<link rel="stylesheet" href="../atj.css"/>
<link rel="stylesheet" href="../oric.css"/>
</head>
<body>
<div id="container">
<div class="banner">
<p class="banner-kicker">Self-Modifying Code on the Oric</p>
<h1 class="banner-title">{title}</h1>
</div>
<div id="content">
<p class="crumbs"><a href="../index.html">Oric Articles</a> &middot; {nav}</p>
{body}
<p class="crumbs"><a href="../index.html">Back to the series index</a></p>
</div>
<div id="footer"><p class="copyright">Copyright 2011&ndash;2026 Paul F. Johnson</p></div>
</div>
</body>
</html>
"""


def parts():
    """Return (slug, title) for each article directory, in order."""
    found = []
    for directory in sorted(p for p in (ROOT / "series").iterdir() if p.is_dir()):
        readme = directory / "README.md"
        text = readme.read_text(encoding="utf-8")
        match = re.search(r"^## (.+)$", text, re.M)
        if match is None:
            raise SystemExit(f"{readme} has no '## ' article title")
        found.append((directory.name, match.group(1).strip()))
    return found


def fix_links(html: str, slug: str) -> str:
    """Point series links at the generated pages, keep other local files working."""
    html = re.sub(
        r'href="\.\./(\d\d-[a-z0-9-]+)(?:/[^"]*)?"',
        lambda m: f'href="{m.group(1)}.html"',
        html,
    )

    def local(match):
        href = match.group(1)
        if re.match(r"^(?:[a-z]+:|#|/|\.\./|.*\.html$)", href):
            return match.group(0)
        return f'href="../series/{slug}/{href}"'

    return re.sub(r'href="([^"]+)"', local, html)


def convert(slug: str, title: str, siblings, position: int) -> None:
    source = ROOT / "series" / slug / "README.md"
    text = source.read_text(encoding="utf-8")

    body_md = text[re.search(r"^## .+$", text, re.M).end():].lstrip("\n")
    body_md = re.sub(r"^---\n+", "", body_md)

    body = markdown.markdown(
        body_md,
        extensions=["tables", "fenced_code", "sane_lists"],
        output_format="html5",
    )
    body = fix_links(body, slug)

    nav = []
    if position > 0:
        prev_slug, prev_title = siblings[position - 1]
        short = prev_title.split("—")[-1].strip()
        nav.append(f'<a href="{prev_slug}.html">&larr; {short}</a>')
    if position + 1 < len(siblings):
        next_slug, next_title = siblings[position + 1]
        short = next_title.split("—")[-1].strip()
        nav.append(f'<a href="{next_slug}.html">{short} &rarr;</a>')

    page = TEMPLATE.format(
        title=title,
        nav=" &middot; ".join(nav) or "The complete series",
        body=body,
    )

    OUT.mkdir(exist_ok=True)
    target = OUT / f"{slug}.html"
    target.write_text(page, encoding="utf-8")
    print(f"{source} -> {target}")


if __name__ == "__main__":
    series = parts()
    for index, (slug, title) in enumerate(series):
        convert(slug, title, series, index)
