"""Export the built-in English catalogs as a copyable language pack."""

import argparse
import json
from pathlib import Path
import subprocess


ROOT = Path(__file__).resolve().parents[1]
TARGET = ROOT / 'locales' / 'en.json'
EXPORT = """
assert(loadfile('test/support.lua'))().bootstrap('test')
local player = require 'player.src.localizations'
local material = require('src.material.localizations').MaterialLocalizations
local json = require 'elxlibs.json'
io.write(json.dumps({ player = player.catalog().en, material = material.catalog().en }))
"""


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check', action='store_true', help='compare without writing')
    args = parser.parse_args()
    result = subprocess.run(['luajit', '-'], cwd=ROOT, input=EXPORT.encode(), stdout=subprocess.PIPE, check=True)
    messages = json.loads(result.stdout)
    pack = dict(version=1, locale='en', name='English', messages=messages)
    content = json.dumps(pack, ensure_ascii=False, indent=4, sort_keys=True) + '\n'
    if args.check:
        if not TARGET.is_file() or TARGET.read_text(encoding='utf-8') != content:
            raise SystemExit('Outdated locales/en.json; run python tools/generate_locale.py')
    else:
        TARGET.write_text(content, encoding='utf-8')
    print(', '.join(f'{domain}: {len(keys)}' for domain, keys in sorted(messages.items())))


if __name__ == '__main__':
    main()
