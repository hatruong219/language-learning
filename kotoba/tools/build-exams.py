#!/usr/bin/env python3
"""Gom đề thi thử kotoba/exams/*.json thành assets/exams.json (app đọc file này).

Mỗi file nguồn là MỘT đề (định dạng: kotoba/README.md, mục "Đề thi thử").
Script kiểm cấu trúc và dừng (thoát 1) nếu có lỗi, để đề hỏng không lọt vào app:
  - id duy nhất, level dạng N5/N4…, 1 <= from <= to, minutes > 0
  - mỗi câu đúng 4 lựa chọn khác nhau, answer nằm trong options, có explain
  - câu nghe có script, câu đọc có passage
  - prompt không lẫn hướng dẫn tiếng Việt kiểu mũi tên "→"
  - KHÔNG trùng câu giữa các đề (luyện đề nhiều lần thì câu lặp = thuộc đáp án):
    cùng đề bài + cùng bộ lựa chọn, cùng đoạn đọc, cùng hội thoại nghe

Thêm đề: thả file vào kotoba/exams/, chạy
  python3 kotoba/tools/build-exams.py
  python3 kotoba/tools/subset-fonts.py        # nếu đề có chữ Hán/kana mới
  python3 kotoba/tools/check-font-coverage.py
rồi flutter analyze + flutter test.
"""

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "exams"
OUT = ROOT / "assets/exams.json"


def check_q(where: str, q: dict, errs: list[str], need_prompt: bool = True) -> None:
    opts = q.get("options")
    if not isinstance(opts, list) or len(opts) != 4:
        errs.append(f"{where}: cần đúng 4 lựa chọn")
        return
    clean = [str(o).strip() for o in opts]
    if len(set(clean)) != 4 or any(not o for o in clean):
        errs.append(f"{where}: lựa chọn trùng hoặc rỗng {clean}")
    if str(q.get("answer", "")).strip() not in clean:
        errs.append(f"{where}: answer {q.get('answer')!r} không nằm trong options")
    if not str(q.get("explain", "")).strip():
        errs.append(f"{where}: thiếu explain")
    p = str(q.get("prompt", ""))
    if need_prompt and not p.strip():
        errs.append(f"{where}: thiếu prompt")
    if "→" in p:
        errs.append(f"{where}: prompt có mũi tên/câu mẫu thừa")


def check_exam(name: str, e: dict) -> list[str]:
    errs: list[str] = []
    for k in ("id", "title", "level", "from", "to"):
        if k not in e:
            errs.append(f"{name}: thiếu {k}")
    if errs:
        return errs
    if not re.fullmatch(r"N[1-5]", str(e["level"])):
        errs.append(f"{name}: level phải dạng N5/N4…")
    if not (1 <= int(e["from"]) <= int(e["to"])):
        errs.append(f"{name}: from/to sai")
    if int(e.get("minutes", 30)) <= 0:
        errs.append(f"{name}: minutes phải > 0")
    for sec in ("vocab", "grammar"):
        for i, q in enumerate(e.get(sec) or []):
            check_q(f"{name} {sec}[{i}]", q, errs)
    for pi, ps in enumerate(e.get("reading") or []):
        if not str(ps.get("passage", "")).strip():
            errs.append(f"{name} reading[{pi}]: thiếu passage")
        for qi, q in enumerate(ps.get("questions") or []):
            check_q(f"{name} reading[{pi}].q[{qi}]", q, errs)
    for i, q in enumerate(e.get("listening") or []):
        check_q(f"{name} listening[{i}]", q, errs, need_prompt=False)
        if not [s for s in (q.get("script") or []) if str(s.get("text", "")).strip()]:
            errs.append(f"{name} listening[{i}]: thiếu script")
    total = sum(len(e.get(s) or []) for s in ("vocab", "grammar", "listening")) + sum(
        len(p.get("questions") or []) for p in (e.get("reading") or [])
    )
    if total == 0:
        errs.append(f"{name}: đề không có câu nào")
    return errs


def _norm(s: object) -> str:
    return re.sub(r"\s+", "", str(s))


def fingerprints(e: dict):
    """(khoá, vị trí) của mọi câu/đoạn trong đề, để soát trùng giữa các đề."""
    for sec in ("vocab", "grammar"):
        for i, q in enumerate(e.get(sec) or []):
            opts = "|".join(sorted(_norm(o) for o in q.get("options") or []))
            yield (sec, _norm(q.get("prompt", "")) + "|" + opts), f"{sec}[{i}]"
    for pi, ps in enumerate(e.get("reading") or []):
        yield ("reading", _norm(ps.get("passage", ""))), f"reading[{pi}]"
    for i, q in enumerate(e.get("listening") or []):
        text = "".join(_norm(s.get("text", "")) for s in q.get("script") or [])
        yield ("listening", text), f"listening[{i}]"


def main() -> int:
    exams, errs, ids = [], [], set()
    seen: dict[tuple[str, str], str] = {}
    for f in sorted(SRC.glob("*.json")):
        try:
            e = json.loads(f.read_text(encoding="utf-8"))
        except json.JSONDecodeError as ex:
            errs.append(f"{f.name}: JSON hỏng ({ex})")
            continue
        errs += check_exam(f.name, e)
        if e.get("id") in ids:
            errs.append(f"{f.name}: id {e.get('id')} bị trùng")
        ids.add(e.get("id"))
        for key, where in fingerprints(e):
            if key in seen:
                errs.append(f"{f.name} {where}: trùng câu với {seen[key]}")
            else:
                seen[key] = f"{f.name} {where}"
        exams.append(e)
    if errs:
        print("\n".join(errs))
        return 1
    exams.sort(key=lambda e: (e["level"], e["from"], e["to"], e["id"]))
    OUT.write_text(
        json.dumps({"version": 1, "exams": exams}, ensure_ascii=False, indent=1) + "\n",
        encoding="utf-8",
    )
    print(f"OK: {len(exams)} đề → {OUT.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
