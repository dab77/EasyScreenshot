#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
site=/etc/nginx/sites-available/clipshelf
snippet=/etc/nginx/snippets/easyscreenshot.conf
counter=/etc/nginx/conf.d/easyscreenshot.conf
backup=$(mktemp -d /root/easyscreenshot-nginx.XXXXXX)
echo "Backup $backup"
for path in "$site" "$snippet" "$counter"; do
  if [[ -e "$path" ]]; then cp -p "$path" "$backup/$(basename "$(dirname "$path")")"; fi
done
restore() {
  for path in "$site" "$snippet" "$counter"; do
    saved="$backup/$(basename "$(dirname "$path")")"
    if [[ -e "$saved" ]]; then cp -p "$saved" "$path"; else rm -f "$path"; fi
  done
}
trap restore ERR
install -d -m755 /var/www/easyscreenshot/dist /usr/local/lib/easyscreenshot
install -m644 locations.conf "$snippet"
install -m644 counter.conf "$counter"
python3 - "$site" <<'PY'
from pathlib import Path
import sys
site = Path(sys.argv[1])
text = site.read_text()
include = "include /etc/nginx/snippets/easyscreenshot.conf;"
marker = "location = /clipshelf {"
if include not in text:
    text = text.replace(marker, include + "\n\n    " + marker)
if "Disallow: /easyscreenshot" not in text:
    text = text.replace(r"Disallow: /clipshelf\n", r"Disallow: /clipshelf\nDisallow: /easyscreenshot\n")
if text.count(include) != 2 or text.count("Disallow: /easyscreenshot") != 2:
    raise SystemExit("Check HTTP and HTTPS server blocks")
site.write_text(text)
PY
nginx -t
systemctl reload nginx
trap - ERR
install -m644 counter.py /usr/local/lib/easyscreenshot/
install -m644 easyscreenshot-downloads.service /etc/systemd/system/
systemctl daemon-reload
systemctl enable easyscreenshot-downloads.service
systemctl restart easyscreenshot-downloads.service
sleep 3
systemctl is-active easyscreenshot-downloads.service
cat /var/www/easyscreenshot/downloads.json
