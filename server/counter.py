"""Track the last complete line across runs and nginx log rotation."""
import json
import time
from pathlib import Path

state = Path('/var/lib/easyscreenshot/state.json')
public = Path('/var/www/easyscreenshot/downloads.json')
log = Path('/var/log/nginx/easyscreenshot-zip.log')


def write(path, data):
    tmp = path.with_suffix('.tmp')
    tmp.write_text(json.dumps(data) + '\n')
    tmp.replace(path)


def read_entries(path, position):
    with path.open('rb') as stream:
        stream.seek(position)
        count = 0
        while True:
            start = stream.tell()
            line = stream.readline()
            if not line.endswith(b'\n'):
                return start, count
            count += 1


def update():
    previous = json.loads(state.read_text()) if state.exists() else {}
    stat = log.stat()
    count = previous.get('downloads', 0)
    offset = previous.get('offset', 0)
    if previous.get('inode') != stat.st_ino:
        rotated = log.with_suffix('.log.1')
        if rotated.exists() and rotated.stat().st_ino == previous.get('inode'):
            count += read_entries(rotated, offset)[1]
        offset = 0
    offset, added = read_entries(log, offset if offset <= stat.st_size else 0)
    current = dict(inode=stat.st_ino, offset=offset, downloads=count + added)
    if current != previous or not public.exists():
        write(state, current)
        write(public, dict(downloads=count + added))


if __name__ == '__main__':
    while True:
        update()
        time.sleep(2)
