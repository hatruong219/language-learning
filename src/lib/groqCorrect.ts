// Chữa bài dịch Việt → Nhật (Kotoba → Ngữ pháp → Luyện dịch → /kotoba-app/api/correct).
//
// Khung chữa theo prompt anh soạn (giáo viên xưng "em", chữa từng câu, bảng
// Anh viết | Sửa | Vì sao, ngữ pháp bài mấy, tổng kết, 3 câu mới), nhưng bắt
// model trả JSON để app tự dựng giao diện thay vì in markdown thô.
import { TranslateError } from './groqTranslate'

const GROQ_CHAT_URL = 'https://api.groq.com/openai/v1/chat/completions'
const TIMEOUT_MS = 55_000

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
  next: Array<{ vi: string; hints: string[] }>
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

Trả về JSON thuần (không markdown bao ngoài), đúng ${items.length} phần tử "items" theo thứ tự câu:
{
  "items": [
    {
      "verdict": "correct" | "wrong" | "blank",
      "user": "chép NGUYÊN VĂN bài anh, bọc cụm sai trong **...**; bỏ trống thì \\"(bỏ trống)\\"",
      "answer": "câu đúng, bọc cụm đã sửa trong **...**",
      "errors": [{"wrote": "cụm anh viết", "fix": "cụm sửa", "why": "vì sao, ngắn, nêu bài mấy nếu có", "kind": "ngữ pháp"}],
      "grammar": {"lesson": 2, "pattern": "mẫu câu, vd N1 は N2 です", "meaning": "nghĩa", "notes": ["giải thích từng trợ từ / cụm quan trọng, mỗi ý một dòng"]}
    }
  ],
  "summary": ["2–3 dòng tổng kết: số câu đúng, lỗi ngữ pháp lặp lại, bài cần ôn"],
  "next": [{"vi": "3 câu dịch mới đánh đúng vào các lỗi đó, tiếng Việt", "hints": ["từ gợi ý bằng kana nếu cần"]}]
}
Trong "notes", "why", "meaning", "summary" có thể bọc chữ Nhật quan trọng trong **...** để in đậm.`
}

function str(v: unknown, max = MAX_FIELD): string {
  return typeof v === 'string' ? v.trim().slice(0, max) : ''
}

function strList(v: unknown, maxItems: number, max = MAX_FIELD): string[] {
  return Array.isArray(v) ? v.map((x) => str(x, max)).filter(Boolean).slice(0, maxItems) : []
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
  if (items.length !== expected || items.some((it) => !it.answer)) {
    throw new TranslateError(502, 'AI chữa thiếu câu, thử lại.')
  }
  const next = (Array.isArray(obj.next) ? obj.next : []).slice(0, 3).map((n) => {
    const o = (n ?? {}) as Record<string, unknown>
    return { vi: str(o.vi, 200), hints: strList(o.hints, 6, 40) }
  }).filter((n) => n.vi)
  return { items, summary: strList(obj.summary, 4, 400), next }
}

async function call(apiKey: string, model: string, prompt: string): Promise<Response> {
  return fetch(GROQ_CHAT_URL, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${apiKey}` },
    body: JSON.stringify({
      model,
      messages: [{ role: 'user', content: prompt }],
      temperature: 0.2,
      max_tokens: 8000,
      response_format: { type: 'json_object' },
      // Chữa bài cần đúng hơn cần nhanh: suy luận vừa.
      ...(model.startsWith('openai/gpt-oss') ? { reasoning_effort: 'medium' } : {}),
    }),
    signal: AbortSignal.timeout(TIMEOUT_MS),
  })
}

export async function correctTranslations(items: CorrectInput[], lessons: number[]): Promise<CorrectResult> {
  const apiKey = process.env.GROQ_API_KEY
  if (!apiKey) throw new TranslateError(500, 'Chưa cấu hình AI chữa bài.')

  const primary = process.env.GROQ_TRANSLATE_MODEL ?? 'openai/gpt-oss-120b'
  const fallback = process.env.GROQ_TRANSLATE_MODEL_FALLBACK ?? 'openai/gpt-oss-20b'
  const prompt = buildPrompt(items, lessons)

  let lastError: TranslateError | null = null
  for (const model of [primary, fallback]) {
    let res: Response
    try {
      res = await call(apiKey, model, prompt)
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
      return parseCorrection(data.choices?.[0]?.message?.content ?? '', items.length)
    } catch (err) {
      lastError = err instanceof TranslateError ? err : new TranslateError(502, 'Không chữa được, thử lại.')
      console.error('[correct] parse failed:', model)
    }
  }
  throw lastError ?? new TranslateError(502, 'Không chữa được, thử lại.')
}
