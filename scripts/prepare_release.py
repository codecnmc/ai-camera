"""Build a signed APK release manifest and a byte-exact delta against the last APK."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import struct
import zipfile


def entries(path, data):
    # The raw compressed payload often stays identical even when alignment changes.
    with zipfile.ZipFile(path) as apk:
        for entry in apk.infolist():
            if entry.compress_size < 4096:
                continue
            name_len, extra_len = struct.unpack_from('<HH', data, entry.header_offset + 26)
            start = entry.header_offset + 30 + name_len + extra_len
            yield start, entry.compress_size


def delta(base, target, data, directory):
    old = base.read_bytes()
    offsets = {hashlib.sha256(old[i:i+n]).digest(): i for i, n in entries(base, old)}
    operations = []
    cursor = 0
    patch = directory / (target.stem + '.delta')
    with patch.open('wb') as out:
        def literal(end):
            if end > cursor:
                operations.append([-1, end - cursor])
                out.write(data[cursor:end])

        for start, size in sorted(entries(target, data)):
            source = offsets.get(hashlib.sha256(data[start:start+size]).digest())
            if source is None:
                continue
            literal(start)
            operations.append([source, size])
            cursor = start + size
        literal(len(data))
    return {'base': hashlib.sha256(old).hexdigest(), 'operations': operations,
            'patchSize': patch.stat().st_size}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('apk', type=Path)
    parser.add_argument('version')
    parser.add_argument('code', type=int)
    parser.add_argument('--base', type=Path)
    args = parser.parse_args()
    if not re.fullmatch(r'[0-9]+\.[0-9]+\.[0-9]+', args.version):
        parser.error('Expected a numeric X.Y.Z version')
    directory = Path('dist')
    directory.mkdir(exist_ok=True)
    target = directory / f'Yingka-{args.version}-arm64.apk'
    data = args.apk.read_bytes()
    target.write_bytes(data)
    manifest = {'version': args.version, 'code': args.code, 'size': len(data),
                'sha256': hashlib.sha256(data).hexdigest()}
    if args.base:
        manifest.update(delta(args.base, target, data, directory))
    (directory / 'yingka.json').write_text(json.dumps(manifest), encoding='utf-8')


if __name__ == '__main__':
    main()
