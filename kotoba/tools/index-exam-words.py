#!/usr/bin/env python3
"""Gắn từ vựng Minna vào từng câu của đề thi thử → assets/exam-words.json.

App dùng file này để:
  - đếm từ đã gặp / đã nắm / đang yếu sau mỗi lần nộp bài,
  - biết đề nào chứa từ yếu (gợi ý đề làm tiếp),
  - tra nhanh offline khi bôi đen một từ lúc chữa bài.

Tiếng Nhật viết liền, nên tách từ bằng janome (chạy lúc soạn đề, KHÔNG chạy
trên Vercel; kết quả được commit). Động từ/tính từ đã chia đưa về dạng gốc
(行きました → 行く) rồi so với dạng gốc của từ trong giáo trình (いきます → いく).

Cần:  uv venv ~/.venvs/kotoba && uv pip install --python ~/.venvs/kotoba/bin/python janome
Chạy (sau build-exams.py):  ~/.venvs/kotoba/bin/python tools/index-exam-words.py

Định dạng ra:
  {"version": 1, "exams": {"<exam id>": {
      "q":   {"<question id>": {"w": [word id…], "k": [word id…]}},
      "lex": {"<chữ trong đề>": [word id…]}}}}
  word id = "<bài>:<word>" giống Word.id trong lib/data/vocabulary.dart.
  w = mọi từ trong câu; k = từ "chịu trách nhiệm" khi làm sai (chỉ câu từ vựng).
  question id giống Exam.fromJson: v1…, g1…, r1… (đếm qua mọi đoạn), l1….
"""

from __future__ import annotations

import json
import re
import sys
from pathlib import Path

try:
    from janome.tokenizer import Tokenizer
except ImportError:
    sys.exit("Thiếu janome — xem phần 'Cần' ở đầu file.")

ROOT = Path(__file__).resolve().parent.parent
EXAMS = ROOT / "assets/exams.json"
VOCAB = ROOT / "assets/vocabulary.json"
OUT = ROOT / "assets/exam-words.json"

TOK = Tokenizer()
INFLECT = ("動詞", "形容詞", "助動詞")
SKIP_ALONE = ("助詞", "助動詞", "記号")
MAX_SPAN = 6


def hira(s: str) -> str:
    return "".join(chr(ord(ch) - 0x60) if "ァ" <= ch <= "ヶ" else ch for ch in s)


_reading_cache: dict[str, str] = {}


def base_reading(base: str) -> str:
    if base not in _reading_cache:
        toks = list(TOK.tokenize(base))
        _reading_cache[base] = hira("".join(t.reading if t.reading != "*" else t.surface for t in toks))
    return _reading_cache[base]


def norm(t) -> tuple[str, str]:
    """(khoá chữ, khoá cách đọc) của một token."""
    pos = t.part_of_speech.split(",")[0]
    if pos in INFLECT and t.base_form != "*":
        return t.base_form, base_reading(t.base_form)
    reading = t.reading if t.reading != "*" else t.surface
    return t.surface, hira(reading)


def forms(raw: str | None) -> set[str]:
    """Các dạng viết của một mục giáo trình: bỏ chú thích cách dùng, tách [tuỳ chọn]."""
    if not raw:
        return set()
    out: set[str] = set()
    s = re.sub(r"\[[^\]]*[～〜][^\]]*\]", "", raw)  # [たばこを～]: chú thích, bỏ
    alt = re.findall(r"[（(]([^）)]+)[）)]", s)
    s = re.sub(r"[（(][^）)]+[）)]", "", s)
    with_opt = re.sub(r"[\[\]]", "", s)
    without = re.sub(r"\[[^\]]*\]", "", s)
    for x in [with_opt, without, *alt]:
        x = re.sub(r"[～〜…。、！？!?\s]", "", x)
        if x:
            out.add(x)
    return out


def key_of(text: str) -> tuple[tuple[str, ...], tuple[str, ...]]:
    toks = [t for t in TOK.tokenize(text) if t.part_of_speech.split(",")[0] != "記号"]
    while toks and toks[-1].part_of_speech.split(",")[0] == "助動詞" and len(toks) > 1:
        toks.pop()  # いきます → いく, でした → (bỏ)
    ks = [norm(t) for t in toks]
    return tuple(k[0] for k in ks), tuple(k[1] for k in ks)


def build_keys(words: list[dict]):
    """Khoá = các token chuẩn hoá NỐI LIỀN: tiếng Nhật toàn kana hay bị janome
    cắt vụn (えき → え + き), nối lại rồi so thì vẫn bắt được."""
    surf: dict[str, set[str]] = {}
    read: dict[str, set[str]] = {}
    for w in words:
        wid = f"{w['lesson']}:{w['word']}"
        for f in forms(w["word"]) | forms(w.get("kanji")) | forms(w.get("reading")):
            ks, kr = key_of(f)
            if ks:
                surf.setdefault("".join(ks), set()).add(wid)
            if kr:
                read.setdefault("".join(kr), set()).add(wid)
    return surf, read


def lesson_of(wid: str) -> int:
    return int(wid.split(":", 1)[0])


def scan(text: str, surf, read, max_lesson: int, lex: dict[str, set[str]]) -> list[str]:
    toks = list(TOK.tokenize(text))
    keys = [norm(t) for t in toks]
    found: list[str] = []
    i = 0
    while i < len(toks):
        hit = None
        for j in range(min(len(toks), i + MAX_SPAN), i, -1):
            if toks[i].part_of_speech.split(",")[0] in SKIP_ALONE:
                break  # không bắt đầu từ ở trợ từ / đuôi chia / dấu
            ids = surf.get("".join(k[0] for k in keys[i:j])) or read.get("".join(k[1] for k in keys[i:j]))
            ids = {x for x in (ids or ()) if lesson_of(x) <= max_lesson}
            if ids:
                hit = (j, ids)
                break
        if not hit:
            i += 1
            continue
        j, ids = hit
        span = "".join(t.surface for t in toks[i:j])
        if len(span) == 1 and not ("一" <= span <= "龯"):
            i = j  # một chữ kana lẻ: gần như luôn do janome cắt sai (いつ → い+つ)
            continue
        ext = span
        k = j
        while k < len(toks) and toks[k].part_of_speech.split(",")[0] == "助動詞":
            ext += toks[k].surface
            k += 1
        for s in {span, ext}:
            lex.setdefault(s, set()).update(ids)
        for x in sorted(ids):
            if x not in found:
                found.append(x)
        i = j
    return found


def main() -> int:
    exams = json.loads(EXAMS.read_text(encoding="utf-8"))["exams"]
    words = json.loads(VOCAB.read_text(encoding="utf-8"))["words"]
    surf, read = build_keys(words)
    out: dict[str, dict] = {}
    for e in exams:
        to = int(e["to"])
        lex: dict[str, set[str]] = {}
        qs: dict[str, dict] = {}

        def add(qid: str, texts: list[str], blame: list[str] | None = None):
            w: list[str] = []
            for t in texts:
                for x in scan(t, surf, read, to, lex):
                    if x not in w:
                        w.append(x)
            entry = {"w": w}
            if blame is not None:
                k: list[str] = []
                for t in blame:
                    for x in scan(t, surf, read, to, {}):
                        if x not in k:
                            k.append(x)
                entry["k"] = k
            qs[qid] = entry

        for i, q in enumerate(e.get("vocab") or []):
            p = str(q.get("prompt", ""))
            target = re.findall(r"「([^」]+)」", p)
            # もんだい1–2: lựa chọn sai là cách đọc/cách viết bịa → chỉ quét đáp án.
            opts = [str(q["answer"])] if int(q.get("mondai", 1)) <= 2 else q["options"]
            add(f"v{i + 1}", [p, *opts], [*(target or [p]), str(q["answer"])])
        for i, q in enumerate(e.get("grammar") or []):
            add(f"g{i + 1}", [str(q.get("prompt", "")), *q["options"]])
        r = 0
        for ps in e.get("reading") or []:
            for q in ps.get("questions") or []:
                r += 1
                add(f"r{r}", [str(ps.get("passage", "")), str(q.get("prompt", "")), *q["options"]])
        for i, q in enumerate(e.get("listening") or []):
            texts = [str(q.get("intro", "")), *(str(s.get("text", "")) for s in q.get("script") or []),
                     str(q.get("question", "")), *q["options"]]
            add(f"l{i + 1}", texts)
        out[e["id"]] = {"q": qs, "lex": {s: sorted(v) for s, v in sorted(lex.items())}}
    OUT.write_text(json.dumps({"version": 1, "exams": out}, ensure_ascii=False, separators=(",", ":")) + "\n",
                   encoding="utf-8")
    n = len({x for e in out.values() for q in e["q"].values() for x in q["w"]})
    print(f"OK: {len(out)} đề, {n} từ khác nhau → {OUT.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
