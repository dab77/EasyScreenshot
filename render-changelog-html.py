#!/usr/bin/env python3
"""Собрать журнал приложения и обновить ссылки на обеих страницах лендинга."""

from __future__ import annotations

import html
import re
import sys
from datetime import date, datetime
from zoneinfo import ZoneInfo
from pathlib import Path

ROOT = Path(__file__).resolve().parent
SOURCE = ROOT / "APP_CHANGELOG.md"
DEST = ROOT / "landing" / "changelog.html"

INLINE_CODE = re.compile(r"`([^`]+)`")


def inline(text: str) -> str:
    parts: list[str] = []
    last = 0
    for match in INLINE_CODE.finditer(text):
        parts.append(html.escape(text[last : match.start()]))
        parts.append("<code>" + html.escape(match.group(1)) + "</code>")
        last = match.end()
    parts.append(html.escape(text[last:]))
    return "".join(parts)


MOSCOW = ZoneInfo("Europe/Moscow")
MONTHS = "января февраля марта апреля мая июня июля августа сентября октября ноября декабря".split()
RELEASE = re.compile(r"## (\d+(?:\.\d+)+ \(\d+\)) — (.+)")


def russian_date(value: str) -> str:
    # Date-only headings already refer to a Moscow calendar day.
    if "T" in value:
        moment = datetime.fromisoformat(value.replace("Z", "+00:00"))
        if moment.tzinfo is None:
            moment = moment.replace(tzinfo=MOSCOW)
        day = moment.astimezone(MOSCOW).date()
    else:
        day = date.fromisoformat(value)
    return f"{day.day} {MONTHS[day.month - 1]} {day.year} года"


def grouped_markdown(markdown: str) -> str:
    """Merge days, accepting both existing daily sections and individual release headers."""
    intro = []
    days = {}
    current = intro
    legacy = False
    for line in markdown.splitlines():
        if line.startswith("## "):
            release = RELEASE.fullmatch(line)
            legacy = release is not None
            if release:
                day = russian_date(release[2])
            else:
                day = line[3:].strip()
            current = days.setdefault(day, [])
            if release:
                if current and current[-1]:
                    current.append("")
                current.append("### " + release[1])
        else:
            current.append("#" + line if legacy and line.startswith("### ") else line)
    if not days:
        raise SystemExit("Missing changelog headings")
    blocks = ["\n".join(intro).strip()]
    for day, entries in days.items():
        blocks.append("## " + day + "\n\n" + "\n".join(entries).strip())
    return "\n\n".join(blocks).strip() + "\n"


def render_body(markdown: str) -> str:
    chunks = []
    in_list = False
    for line in grouped_markdown(markdown).splitlines():
        if not chunks and not line.startswith("## "):
            continue
        if line.startswith("- "):
            if not in_list:
                chunks.append("<ul>")
                in_list = True
            chunks.append("<li>" + inline(line[2:]) + "</li>")
            continue
        if in_list:
            chunks.append("</ul>")
            in_list = False
        if line.startswith("## "):
            if chunks:
                chunks.append("</section>")
            chunks.append('<section class="release">')
            chunks.append("<h2>" + inline(line[3:]) + "</h2>")
        elif line.startswith("### "):
            chunks.append("<h3>" + inline(line[4:]) + "</h3>")
        elif line.startswith("#### "):
            chunks.append("<h4>" + inline(line[5:]) + "</h4>")
        elif line:
            chunks.append("<p>" + inline(line) + "</p>")
    if in_list:
        chunks.append("</ul>")
    chunks.append("</section>")
    return "\n".join(chunks)


def render_page(body: str) -> str:
    return f"""<!DOCTYPE html>
<html lang="ru">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>Что нового — EasyScreenshot</title>
  <meta name="description" content="Что изменилось в приложении EasyScreenshot.">
  <meta name="robots" content="noindex, nofollow, noarchive">
  <link rel="icon" href="icon.png" type="image/png">
  <link rel="stylesheet" href="style.css">
</head>
<body>
  <main class="page changelog">
    <p class="back"><a href="./">EasyScreenshot</a></p>
    <h1>Что нового</h1>
    <p class="lead">История обновлений EasyScreenshot для macOS.</p>
    {body}
  </main>
</body>
</html>
"""


def version_links(page: str, build: str) -> str:
    return re.sub(
        r'((?:href|src)="(?:icon\.png|style\.css|downloads\.js|changelog\.html|\./|'
        r'https://flyshark\.ru/easyscreenshot/dist/EasyScreenshot\.zip))(?:\?v=\d+)?"',
        lambda match: f'{match[1]}?v={build}"',
        page,
    )


def main() -> None:
    if not SOURCE.is_file():
        raise SystemExit(f"Missing {SOURCE.name}")
    DEST.parent.mkdir(parents=True, exist_ok=True)
    version, build = (ROOT / "VERSION").read_text().split()
    if not build.isdecimal():
        raise SystemExit("Invalid build number")
    index = DEST.with_name("index.html")
    page = index.read_text(encoding="utf-8")
    page = re.sub(r'(<p class="version" id="app-version">).*?</p>',
                  lambda m: f"{m[1]}Версия {version} ({build})</p>", page)
    index.write_text(version_links(page, build), encoding="utf-8")
    changelog = render_page(render_body(SOURCE.read_text(encoding="utf-8")))
    DEST.write_text(version_links(changelog, build), encoding="utf-8")
    print(DEST.relative_to(ROOT))


if __name__ == "__main__":
    sys.exit(main())
