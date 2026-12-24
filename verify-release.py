#!/usr/bin/env python3
"""Check the exact public files using the same verifier as the app."""
import argparse
import json
import re
import subprocess
from pathlib import Path
from tempfile import TemporaryDirectory

base = 'https://flyshark.ru/easyscreenshot/'
parser = argparse.ArgumentParser()
parser.add_argument('--online', action='store_true')
online = parser.parse_args().online
version, build = Path('VERSION').read_text().split()
label = f'{version} ({build})'


def require(valid, message):
    if not valid:
        raise SystemExit(message)


def fetch(url, dest):
    result = subprocess.run([
        'curl', '--fail', '--silent', '--show-error', '--retry', '2',
        '--max-time', '90', '-A', 'EasyScreenshot-ReleaseCheck',
        '-D', '-', '-o', str(dest), url
    ], check=True, stdout=subprocess.PIPE)
    return result.stdout.lower()


require(re.search(r'^### (.+)$', Path('CHANGELOG.md').read_text(), re.M)[1] == label,
        'CHANGELOG.md does not match VERSION')
with TemporaryDirectory() as tmp:
    root = Path(tmp)
    dist = root if online else Path('dist')
    if online:
        for name in ['manifest.json', 'EasyScreenshot.zip']:
            fetch(base + 'dist/' + name, root / name)
        fetch(base + 'downloads.json', root / 'downloads.json')
        require(type(json.loads((root / 'downloads.json').read_text())['downloads']) is int,
                'Invalid counter')
        fetch('https://flyshark.ru/robots.txt', root / 'robots.txt')
        require('Disallow: /easyscreenshot' in (root / 'robots.txt').read_text(), 'robots.txt')
    subprocess.run(['.build/release-tool', 'verify', dist], check=True)
    for name in ['index.html', 'changelog.html', 'downloads.js', 'style.css', 'icon.png']:
        source = Path('landing') / name
        if online:
            headers = fetch(base + ('' if name == 'index.html' else name), root / name)
            require((root / name).read_bytes() == source.read_bytes(), 'Different online ' + name)
            if name.endswith('.html'):
                require(b'x-robots-tag: noindex, nofollow, noarchive' in headers, 'X-Robots-Tag')
        if name.endswith('.html'):
            require('name="robots" content="noindex, nofollow, noarchive"' in source.read_text(), name)
    index = Path('landing/index.html').read_text()
    for expected in [f'Версия {label}', f'changelog.html?v={build}', f'dist/EasyScreenshot.zip?v={build}']:
        require(expected in index, 'Missing ' + expected)
    print('HTTPS verified' if online else 'Local checks passed')
