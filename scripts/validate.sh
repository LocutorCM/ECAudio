#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WEB="$ROOT/Resources/Web"
for file in "$WEB"/js/*.js; do
  node --check "$file"
done
python3 - "$WEB" <<'PY'
from pathlib import Path
from html.parser import HTMLParser
import re, sys
root = Path(sys.argv[1])
class Parser(HTMLParser):
    pass
pages = list(root.glob('*.html'))
if not pages:
    raise SystemExit('No se encontraron pantallas HTML')
for page in pages:
    Parser().feed(page.read_text(encoding='utf-8'))
    for asset in re.findall(r'(?:src|href)=["\']([^"\']+)["\']', page.read_text(encoding='utf-8')):
        if asset.startswith(('http://', 'https://', '#', 'data:')):
            continue
        if not (root / asset).is_file():
            raise SystemExit(f'Recurso local faltante: {page.name} -> {asset}')
print(f'HTML y recursos locales OK ({len(pages)} pantallas)')
PY
swiftc -frontend -parse "$ROOT/Sources/ECAudio29/main.swift"
echo 'JavaScript y Swift: sintaxis OK'
