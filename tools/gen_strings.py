#!/usr/bin/env python3
"""Makes MagicDuel/Resources/strings.json from the Android strings (values, values-es, values-ru).

Run from the repository root after the android submodule changes. Android's %s becomes %@ and
the escapes are undone; the keys stay the same.
"""
import json
import re
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RES = ROOT / "android/app/src/main/res"
OUT = ROOT / "MagicDuel/Resources/strings.json"


def text(element):
    s = "".join(element.itertext()).strip()
    if len(s) >= 2 and s[0] == '"' and s[-1] == '"':
        s = s[1:-1]
    s = re.sub(r"\\(u[0-9a-fA-F]{4}|.)", unescape, s)
    return re.sub(r"%(\d+\$)?s", r"%\1@", s)


def unescape(match):
    code = match.group(1)
    if code[0] == "u" and len(code) == 5:
        return chr(int(code[1:], 16))
    return {"n": "\n", "t": "\t"}.get(code, code)


def read(folder):
    out = {}
    for element in ET.parse(RES / folder / "strings.xml").getroot():
        name = element.get("name")
        if element.tag == "string":
            out[name] = text(element)
        elif element.tag == "string-array":
            out[name] = [text(item) for item in element]
        elif element.tag == "plurals":
            out[name] = {item.get("quantity"): text(item).replace("%d", "%lld") for item in element}
    return out


def main():
    languages = {"en": read("values"), "es": read("values-es"), "ru": read("values-ru")}
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(languages, ensure_ascii=False, indent=1, sort_keys=True) + "\n", encoding="utf-8")
    print(OUT.relative_to(ROOT), {k: len(v) for k, v in languages.items()})


if __name__ == "__main__":
    main()
