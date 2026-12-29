// Chữa bài dịch Việt → Nhật (Kotoba → Ngữ pháp → Luyện dịch → /kotoba-app/api/correct).
//
// Khung chữa theo prompt anh soạn (giáo viên xưng "em", chữa từng câu, bảng
// Anh viết | Sửa | Vì sao, ngữ pháp bài mấy, tổng kết, 3 câu mới), nhưng bắt
// model trả JSON để app tự dựng giao diện thay vì in markdown thô.
import { TranslateError } from './groqTranslate'

const GROQ_CHAT_URL = 'https://api.groq.com/openai/v1/chat/completions'
/** Tổng thời gian route được chạy (maxDuration 60s), chừa chỗ cho phần còn lại. */
const BUDGET_MS = 55_000

export const MAX_ITEMS = 12
export const MAX_FIELD = 300

export interface CorrectInput {
  vi: string
  hints: string[]
  /** Đáp án tham khảo trong giáo trình; câu do AI ra đề thì để trống. */
  ref: string
  user: string
}

export interface CorrectError {
  wrote: string
  fix: string
  why: string
  /** ngữ pháp · từ vựng · chính tả */
  kind: string
}

export interface CorrectItem {
  verdict: 'correct' | 'wrong' | 'blank'
  user: string
  answer: string
  errors: CorrectError[]
  grammar: { lesson: number | null; pattern: string; meaning: string; notes: string[] }
}

export interface CorrectResult {
  items: CorrectItem[]
  summary: string[]
  next: Array<{ vi: string; hints: string[]; ref: string }>
}

export function lessonRange(lessons: number[]): string {
  const ls = [...new Set(lessons)].filter((n) => Number.isInteger(n) && n > 0).sort((a, b) => a - b)
  if (ls.length === 0) return 'bài 1–25'
  const contiguous = ls.every((n, i) => i === 0 || n === ls[i - 1] + 1)
  if (ls.length === 1) return `bài ${ls[0]}`
  return contiguous ? `bài ${ls[0]}–${ls[ls.length - 1]}` : `bài ${ls.join(', ')}`
}

export function buildPrompt(items: CorrectInput[], lessons: number[]): string {
  const range = lessonRange(lessons)
  const de = items
    .map((it, i) => {
      const hint = it.hints.length ? ` (${it.hints.join(', ')})` : ''
      const ref = it.ref ? `\n   [đáp án tham khảo của giáo trình: ${it.ref}]` : ''
      return `${i + 1}. ${it.vi}${hint}${ref}`
    })
    .join('\n')
  const bai = items.map((it, i) => `${i + 1}. ${it.user.trim() || '(bỏ trống)'}`).join('\n')

  return `Em là giáo viên tiếng Nhật, chữa bài dịch Việt → Nhật cho anh (trình độ N5, giáo trình Minna no Nihongo, đang ôn ${range}). Xưng "em", gọi "anh", viết tiếng Việt.

Chữa LẦN LƯỢT TỪNG CÂU, không bỏ câu nào, kể cả câu anh bỏ trống.

Quy tắc:
1. Bảng lỗi chỉ dùng để đối chiếu lỗi. Mỗi lỗi một dòng: Anh viết | Sửa | Vì sao.
2. Câu đúng hết: verdict "correct", errors rỗng, ngữ pháp nêu ngắn (notes tối đa 1 dòng).
3. Câu bỏ trống: verdict "blank", errors rỗng, vẫn đưa đáp án và giải thích ngữ pháp đầy đủ.
4. Phân biệt lỗi ngữ pháp với lỗi từ vựng, chính tả (trường "kind": "ngữ pháp" | "từ vựng" | "chính tả").
5. Câu anh viết khác đáp án tham khảo nhưng vẫn đúng thì phải công nhận là đúng (verdict "correct", "answer" giữ cách anh viết). Đáp án tham khảo chỉ để tham khảo, không bắt anh viết y hệt.
6. Ngắn gọn nhưng rõ. Không dùng romaji. Chỉ dùng ngữ pháp trong phạm vi bài đã học. Chữ Hán hay kana đều được, không bắt lỗi viết kana thay chữ Hán.

ĐỀ:
${de}

BÀI LÀM:
${bai}

CÁCH CHỮA MỖI CÂU (làm trong đầu, chỉ ghi kết quả):
Bước 1. Tự dịch đề sang câu tiếng Nhật đúng, đúng nghĩa từng chữ của đề (có đáp án tham khảo thì dựa vào đó). Đây là "answer".
Bước 2. So bài anh với câu đúng TỪNG CHỮ, soi kỹ những chỗ người mới học hay sai:
  - "cũng" phải có **も** (không phải は); "và" giữa danh từ là **と**; "của" là **の**.
  - "này / đó / kia" phải đúng **この/その/あの**, **これ/それ/あれ**, **ここ/そこ/あそこ**.
  - trợ từ **は/が/を/に/へ/で/と/から/まで** đúng chỗ.
  - số, giờ, ngày: 5 giờ = **ごじ**, 4 giờ = **よじ**, 9 giờ = **くじ**; "chiều" = **ごご** đặt TRƯỚC giờ (ごご ごじ).
  - danh từ, động từ đúng từ (かさ ≠ けさ), đuôi đúng thì (ます/ました/ません/ませんでした).
  Khác nghĩa so với đề dù chỉ một trợ từ hay một chữ この/あの là SAI, verdict "wrong". Chỉ ghi "correct" khi nghĩa khớp đề hoàn toàn.
Bước 3. KHÔNG tính là lỗi (vẫn "correct" nếu không còn lỗi khác): đổi thứ tự các cụm bổ ngữ (でんしゃで きょうとへ hay きょうとへ でんしゃで đều đúng), thêm/bớt わたしは, viết kana thay chữ Hán, khoảng trắng, dấu câu. Không ghi những thứ đó vào "errors".

VÍ DỤ CHỮA (chỉ để học cách chữa, không chép vào kết quả):
- Đề "Anh Santos cũng là nhân viên công ty phải không?", anh viết サントスさんはかいしゃいんですか。 → wrong; answer サントスさん**も**かいしゃいんですか。; lỗi は → も: "cũng" dùng **も** thay chỗ は (bài 1), kind "ngữ pháp".
- Đề "Cái ô kia là của ai? (かさ)", anh viết このけさはだれのですか。 → wrong; answer **あの** **かさ**はだれのですか。; lỗi この → あの: この = này, その = đó, あの = kia (bài 2), kind "ngữ pháp"; lỗi けさ → かさ: かさ = ô, けさ = sáng nay, kind "từ vựng".
- Đề "Tôi làm việc từ 8 giờ đến 5 giờ.", anh viết わたしははちじからごごじまではたらきます。 → wrong; answer わたしははちじから**ごじ**まではたらきます。; lỗi ごごじ → ごじ: 5 giờ = ごじ, "5 giờ chiều" mới là ごご ごじ, kind "từ vựng".

Trả về JSON thuần (không markdown bao ngoài), đúng ${items.length} phần tử "items" theo thứ tự câu:
{
  "items": [
    {
      "answer": "câu đúng (Bước 1), bọc cụm khác với bài anh trong **...**",
      "user": "chép NGUYÊN VĂN bài anh, bọc cụm sai trong **...**; bỏ trống thì \"(bỏ trống)\"",
      "verdict": "correct" | "wrong" | "blank",
      "errors": [{"wrote": "cụm anh viết", "fix": "cụm sửa", "why": "vì sao, ngắn, nêu bài mấy nếu có", "kind": "ngữ pháp"}],
      "grammar": {"lesson": 2, "pattern": "mẫu câu, chỗ trống ghi N/V/A, vd N1 は N2 です", "meaning": "nghĩa", "notes": ["giải thích từng trợ từ / cụm quan trọng, mỗi ý một dòng"]}
    }
  ],
  "summary": ["2–3 dòng tổng kết: số câu đúng, lỗi lặp lại, bài cần ôn"],
  "next": [
    {"vi": "MỘT câu tiếng Việt mới đánh vào lỗi anh vừa mắc", "hints": ["1–2 từ khó, kana, dạng ます; KHÔNG ghi cả cụm đáp án"], "ref": "đáp án tiếng Nhật của câu này (app giấu, chỉ dùng khi chữa lần sau)"},
    {"vi": "câu thứ hai", "hints": [], "ref": "..."},
    {"vi": "câu thứ ba", "hints": [], "ref": "..."}
  ]
}
"next" có ĐÚNG 3 phần tử, mỗi phần tử một câu, theo luật:
- Câu MỚI, không lặp lại câu nào trong đề: đổi người, danh từ, động từ, nơi chốn, nhưng giữ đúng điểm ngữ pháp anh vừa sai (vd sai も thì câu mới cũng cần も).
- Chỉ dùng từ vựng và ngữ pháp trong phạm vi ${range}.
- "ref" là bản dịch ĐÚNG của chính câu "vi" đó (cùng người, cùng phương tiện, cùng thời gian), viết kana.
- "hints" chỉ ghi danh từ/động từ có thể anh chưa nhớ (kana, động từ dạng ます). KHÔNG ghi trợ từ (も, と, で…), KHÔNG ghi đuôi (ます, ました), không ghi cả cụm đáp án. Không cần gợi ý thì để mảng rỗng.
Trong "notes", "why", "meaning", "summary" có thể bọc chữ Nhật quan trọng trong **...** để in đậm.`
}

function str(v: unknown, max = MAX_FIELD): string {
  return typeof v === 'string' ? v.trim().slice(0, max) : ''
}

function strList(v: unknown, maxItems: number, max = MAX_FIELD): string[] {
  return Array.isArray(v) ? v.map((x) => str(x, max)).filter(Boolean).slice(0, maxItems) : []
}

/** Hai cụm chỉ khác nhau thứ tự chữ (bỏ khoảng trắng, dấu câu). */
export function isReorder(a: string, b: string): boolean {
  const norm = (x: string) => x.replace(/[\s、。,.・]/g, '')
  const x = norm(a)
  const y = norm(b)
  if (!x || x === y || x.length !== y.length) return false
  return [...x].sort().join('') === [...y].sort().join('')
}

export function parseCorrection(content: string, expected: number): CorrectResult {
  const cleaned = content.replace(/^```(?:json)?\s*/i, '').replace(/\s*```$/, '').trim()
  let raw: unknown
  try {
    raw = JSON.parse(cleaned)
  } catch {
    throw new TranslateError(502, 'Kết quả chữa bài không đọc được, thử lại.')
  }
  const obj = (raw ?? {}) as Record<string, unknown>
  const rawItems = Array.isArray(obj.items) ? obj.items : []
  const items: CorrectItem[] = rawItems.slice(0, expected).map((it) => {
    const o = (it ?? {}) as Record<string, unknown>
    const g = (o.grammar ?? {}) as Record<string, unknown>
    const verdict = o.verdict === 'correct' || o.verdict === 'blank' ? o.verdict : 'wrong'
    const errors = Array.isArray(o.errors) ? o.errors : []
    const lesson = typeof g.lesson === 'number' && Number.isFinite(g.lesson) ? Math.round(g.lesson) : null
    return {
      verdict,
      user: str(o.user),
      answer: str(o.answer),
      errors: errors.slice(0, 8).map((e) => {
        const eo = (e ?? {}) as Record<string, unknown>
        return { wrote: str(eo.wrote, 120), fix: str(eo.fix, 120), why: str(eo.why), kind: str(eo.kind, 20) }
      }).filter((e) => e.wrote || e.fix),
      grammar: {
        lesson,
        pattern: str(g.pattern, 120),
        meaning: str(g.meaning, 200),
        notes: strList(g.notes, 8),
      },
    }
  })
  for (const it of items) {
    if (!it.answer && it.verdict === 'correct') it.answer = it.user
    // Model vẫn hay bắt "lỗi" đổi thứ tự cụm (きょうとへ でんしゃで ↔ でんしゃで きょうとへ)
    // dù prompt dặn không: lỗi nào chỉ là hoán vị đúng các chữ ấy thì bỏ.
    const before = it.errors.length
    it.errors = it.errors.filter((e) => !isReorder(e.wrote, e.fix))
    if (before > 0 && it.errors.length === 0 && it.verdict === 'wrong') it.verdict = 'correct'
  }
  if (items.length !== expected || items.some((it) => !it.answer)) {
    throw new TranslateError(502, 'AI chữa thiếu câu, thử lại.')
  }
  const next = (Array.isArray(obj.next) ? obj.next : []).slice(0, 3).map((n) => {
    const o = (n ?? {}) as Record<string, unknown>
    return { vi: str(o.vi, 200), hints: strList(o.hints, 6, 40), ref: str(o.ref, 200) }
  }).filter((n) => n.vi)
  return { items, summary: strList(obj.summary, 4, 400), next }
}

async function call(apiKey: string, model: string, prompt: string, effort: string, timeoutMs: number): Promise<Response> {
  return fetch(GROQ_CHAT_URL, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${apiKey}` },
    body: JSON.stringify({
      model,
      messages: [{ role: 'user', content: prompt }],
      temperature: 0.2,
      max_tokens: 8000,
      response_format: { type: 'json_object' },
      // Chữa bài cần đúng hơn cần nhanh. Mức "medium" bỏ sót lỗi も/あの.
      ...(model.startsWith('openai/gpt-oss') ? { reasoning_effort: effort } : {}),
    }),
    signal: AbortSignal.timeout(timeoutMs),
  })
}

export async function correctTranslations(items: CorrectInput[], lessons: number[]): Promise<CorrectResult> {
  const apiKey = process.env.GROQ_API_KEY
  if (!apiKey) throw new TranslateError(500, 'Chưa cấu hình AI chữa bài.')

  const primary = process.env.GROQ_TRANSLATE_MODEL ?? 'openai/gpt-oss-120b'
  const fallback = process.env.GROQ_TRANSLATE_MODEL_FALLBACK ?? 'openai/gpt-oss-20b'
  const prompt = buildPrompt(items, lessons)

  const started = Date.now()
  let lastError: TranslateError | null = null
  // Model chính đôi khi trả JSON thiếu câu: thử lại nó một lần rồi mới xuống model nhỏ.
  const plan: Array<[string, string]> = [[primary, 'high'], [primary, 'high'], [fallback, 'medium']]
  for (const [model, effort] of plan) {
    const left = BUDGET_MS - (Date.now() - started)
    if (left < 15_000) break // không đủ thời gian cho lượt dự phòng
    let res: Response
    try {
      res = await call(apiKey, model, prompt, effort, left)
    } catch (err) {
      console.error('[correct] Groq request failed:', model, err instanceof Error ? err.name : 'unknown')
      lastError = new TranslateError(504, 'AI chữa quá lâu, thử lại.')
      continue
    }
    if (!res.ok) {
      console.error('[correct] Groq HTTP', res.status, model, (await res.text()).slice(0, 300))
      lastError = res.status === 429
        ? new TranslateError(429, 'AI đang quá tải, thử lại sau ít phút.')
        : new TranslateError(502, `Không chữa được (Groq ${res.status}), thử lại.`)
      continue
    }
    const data = (await res.json()) as { choices?: Array<{ message?: { content?: string } }> }
    try {
      const out = parseCorrection(data.choices?.[0]?.message?.content ?? '', items.length)
      console.log('[correct] ok', model, effort, `${Date.now() - started}ms`)
      return out
    } catch (err) {
      lastError = err instanceof TranslateError ? err : new TranslateError(502, 'Không chữa được, thử lại.')
      console.error('[correct] parse failed:', model)
    }
  }
  throw lastError ?? new TranslateError(502, 'Không chữa được, thử lại.')
}
