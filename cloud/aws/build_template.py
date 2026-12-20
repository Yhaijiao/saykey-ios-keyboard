"""Assemble saykey-gpu.yaml so the Lambda's inline code is exactly power.py."""
from pathlib import Path

HERE = Path(__file__).resolve().parent


def build():
    code = ''.join('          ' + line if line.strip() else '\n'
                   for line in (HERE / 'power.py').read_text().splitlines(keepends=True))
    return (HERE / 'template.head.yaml').read_text() + code + (HERE / 'template.tail.yaml').read_text()


if __name__ == '__main__':
    (HERE / 'saykey-gpu.yaml').write_text(build())
