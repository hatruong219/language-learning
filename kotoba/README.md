# Kotoba (Flutter web)

App học từ vựng, kanji, ngữ pháp tiếng Nhật, chạy như PWA tại `/kotoba-app/app/` của site này.

## Nguồn gốc
Copy từ repo `hatruong219/kotoba` (máy local: `/home/gnourt/my-project/mnn-flashcard`). Repo đó giữ làm bản build iOS sau này. Hai bên sẽ **lệch nhau dần**: sửa cho bản web thì sửa ở đây, đừng kỳ vọng đồng bộ ngược.

## Chạy local
Cần Flutter 3.32.0. Chạy `pnpm dev` ở root (cổng 3000), rồi:

```bash
cd kotoba
flutter run -d chrome --dart-define=KOTOBA_API_BASE=http://localhost:3000/kotoba-app
```

`KOTOBA_API_BASE` mặc định `/kotoba-app` (cùng origin, không CORS). Đồng bộ gọi `$base/api/kotoba/...`, STT gọi `$base/api/stt`.

## Test
```bash
cd kotoba
flutter analyze
flutter test
```

## Build
Từ root: `pnpm build:kotoba` (`scripts/build-kotoba-web.sh`) → `flutter build web --base-href /kotoba-app/app/` rồi chép vào `public/kotoba-app/app` (gitignored). Vercel tự chạy trước `next build`.

## Công cụ (`tools/`, cần `pip install --user fonttools`)
- `make-app-icon.py`: sinh icon PWA/favicon từ `assets/app-icon-source.png`.
- `subset-fonts.py`: sinh font con Noto Sans / Noto Sans JP vào `assets/fonts/`. Chạy lại khi thêm chuỗi UI hoặc kanji mới (không chạy trên CI).
- `check-font-coverage.py` (`--write` để ghi lại `font-coverage.txt`): kiểm mọi ký tự UI có trong font; thiếu thì CanvasKit tải font từ Google lúc chạy.

## Lưu trữ
- Tiến độ, cài đặt, dữ liệu đồng bộ lưu trong IndexedDB của trình duyệt (DB `kotoba`, object store `kv`, ghi nguyên tử bằng transaction). Không lưu trên server.
- Cài đặt → Sao lưu: xuất/nhập JSON `{app: "mnn_flashcard", version: 1, words: {...}}`, cùng định dạng với app iOS. Nhập sẽ cất bản hiện tại vào khoá `progress.json.before-import` trước khi thay.
- Dữ liệu từ máy chủ chỉ tải khi người dùng bấm đồng bộ; chưa bấm thì dùng bản đóng gói trong `assets/`.

## Luyện nói (mic)
Ghi âm WAV (tối đa 8 giây) → `POST /kotoba-app/api/stt` → Groq Whisper trả `{text}`.
- Chỉ gửi âm thanh, **không gửi đáp án mong đợi** (tránh mớm cho Whisper).
- Silence gating: dừng khi im lặng 1,5 giây sau khi đã nghe tiếng; không vượt ngưỡng tiếng nói thì không gửi gì lên server.
- Cần quyền micro và kết nối mạng.

## Giới hạn đã biết
- Mở nhiều tab cùng lúc: tab ghi sau ghi đè tab trước, không merge.
- iOS: app ở màn hình chính có bộ nhớ riêng, tách khỏi Safari; xuất sao lưu ở Safari rồi nhập lại sau khi cài.
- iOS có thể xoá dữ liệu của web app lâu không mở; nên xuất sao lưu định kỳ.

## Đề thi thử (tab Luyện tập → Thi thử)
Đề soạn sẵn, KHÔNG sinh lúc chạy. Mỗi đề một file `exams/<id>.json`; app đọc bản gộp `assets/exams.json`.

Thêm đề:
1. Thả file vào `exams/` (id duy nhất, ví dụ `n5-b01-08-2`).
2. `python3 tools/build-exams.py` — kiểm cấu trúc (4 lựa chọn khác nhau, đáp án nằm trong lựa chọn, có lời giải…) và **không trùng câu với đề khác** (cùng đề bài + bộ lựa chọn, cùng đoạn đọc, cùng hội thoại nghe), rồi gộp. Lỗi thì thoát 1.
   Sau đó `~/.venvs/kotoba/bin/python tools/index-exam-words.py` — gắn từ vựng Minna vào từng câu (`assets/exam-words.json`, tách từ bằng janome; cài: `uv venv ~/.venvs/kotoba && uv pip install --python ~/.venvs/kotoba/bin/python janome`). Quên bước này thì `test/exam_vocab_test.dart` báo đỏ.
3. `python3 tools/subset-fonts.py` + `python3 tools/check-font-coverage.py` (đề có thể thêm kanji/ký tự mới).
4. `flutter analyze` + `flutter test` (`test/exam_test.dart` soát lại toàn bộ đề).

Định dạng một đề:
```json
{
  "id": "n5-b01-04-1", "title": "Đề N5 · Bài 1–4 · số 1",
  "level": "N5", "from": 1, "to": 4, "minutes": 30,
  "vocab":   [{"mondai": 1, "prompt": "", "options": ["","","",""], "answer": "", "explain": ""}],
  "grammar": [{"mondai": 2, "prompt": "＿＿ ＿＿ ★ ＿＿ ですか。", "options": [...], "answer": "cụm ở ★", "explain": ""}],
  "reading": [{"passage": "", "questions": [{"prompt": "", "options": [...], "answer": "", "explain": ""}]}],
  "listening": [{"type": "かだいりかい", "intro": "", "script": [{"who": "M", "text": ""}], "question": "", "options": [...], "answer": "", "explain": ""}]
}
```
- `from`/`to`: phạm vi bài Minna. Bộ lọc "Có bài N" hiện mọi đề có `from ≤ N ≤ to`; `level` cho bộ lọc cấp.
- Đề ngắn (30 phút): vocab 3/3/4/2 câu theo もんだい 1–4, grammar 6 + 3 câu ★, 1 đoạn đọc 2 câu, 4 câu nghe.
- Đề vừa (60 phút, 45 câu): vocab 4/4/5/3, grammar 9 + 4 câu ★, 2 đoạn đọc × 2 câu, 12 câu nghe (mỗi loại 3).
- Đề thật N5 (~67 câu, 90 phút): chữ–từ ~21, ngữ pháp ~17, đọc ~5, nghe ~24.
- Chỉ dùng từ vựng `lesson ≤ to` trong `assets/vocabulary.json`, kanji N5; câu ★ phải chỉ có MỘT cách xếp cho ra cụm ở ★; lời giải không xưng hô.
- Học từ qua luyện đề (`lib/data/exam_vocab.dart`): mỗi lần nộp, từ trong câu làm đúng được cộng một lượt; đủ 3 lần nộp liên tiếp là "đã nắm". Sai câu **từ vựng** hoặc bôi đen tra từ (đoạn ≤ 3 từ) thì từ thành "yếu", đếm lại từ 0. Danh sách đề hiện số từ N5 đã nắm, số từ yếu, và gợi ý đề chưa Mastered có nhiều từ yếu nhất.
- "Mark as Mastered": đề đã thuộc, cất khỏi danh sách mặc định (bộ lọc To do / Mastered / All). Thẻ đề viền xanh/đỏ theo lần nộp gần nhất đạt/chưa đạt.
- Chữa bài (không phải lúc đang thi): bôi đen chữ bất kỳ → nút "Tra". Một từ Minna → tra offline (`assets/exam-words.json` + `vocabulary.json`); cụm/đoạn → Groq qua `/kotoba-app/api/translate` (dịch, cách đọc, từng từ, ngữ pháp), kết quả nhớ trong máy (`translate-cache.json`, 400 mục).
- Điểm quy đổi như đề thật: kiến thức + đọc /120, nghe /60, đỗ khi tổng ≥ 80, phần 1 ≥ 38, phần 2 ≥ 19.
