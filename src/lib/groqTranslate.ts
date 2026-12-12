// Dịch đoạn tiếng Nhật người học bôi đen lúc chữa đề (Kotoba → /kotoba-app/api/translate).
// Trả về bản dịch + cách đọc + từng từ + mẫu ngữ pháp, giải thích bằng tiếng Việt.
const GROQ_CHAT_URL = 'https://api.groq.com/openai/v1/chat/completions'
const TIMEOUT_MS = 15_000

export const MAX_TEXT = 400
export const MAX_CONTEXT = 600

export class TranslateError extends Error {
  constructor(
    public readonly status: number,
    message: string,
  ) {
    super(message)
    this.name = 'TranslateError'
  }
}

export interface TranslateWord {
  jp: string
  reading: string
  vi: string
}

export interface TranslateGrammar {
  pattern: string
  match: string
  vi: string
}

export interface TranslateResult {
  vi: string
  reading: string
  words: TranslateWord[]
  grammar: TranslateGrammar[]
}

function buildPrompt(text: string, context: string): string {
  return `Bạn là giáo viên tiếng Nhật cho người Việt đang học sơ cấp (giáo trình Minna no Nihongo, JLPT N5–N4).
Người học bôi đen đoạn sau trong một đề thi thử và muốn hiểu nó.

ĐOẠN BÔI ĐEN:
"""
${text}
"""
${context ? `\nCÂU/ĐOẠN CHỨA NÓ (chỉ để hiểu ngữ cảnh, KHÔNG dịch phần này):\n"""\n${context}\n"""\n` : ''}
Yêu cầu:
- "vi": bản dịch tiếng Việt tự nhiên của ĐOẠN BÔI ĐEN (nếu chỉ là một từ thì ghi nghĩa của từ trong ngữ cảnh).
- "reading": cách đọc toàn bộ đoạn bôi đen bằng hiragana (giữ nguyên dấu câu).
- "words": các từ có nghĩa trong đoạn (bỏ trợ từ đơn như は, を, に), theo thứ tự xuất hiện, tối đa 12. "jp" chép đúng chữ trong đoạn, "reading" hiragana, "vi" nghĩa ngắn. Động từ/tính từ đã chia thì "vi" ghi kèm dạng gốc, ví dụ "đi (行く, quá khứ lịch sự)".
- "grammar": các cấu trúc ngữ pháp có trong đoạn, theo thứ tự xuất hiện, tối đa 6. Không có thì để mảng rỗng.
  + "pattern": viết dạng CÔNG THỨC, chỗ trống ghi loại từ: N (danh từ), V-ます, V-て, V-る (thể từ điển), V-た, V-ない, A-い (tính từ đuôi い), A-な (tính từ đuôi な); nhiều chỗ trống cùng loại thì đánh số N1, N2. Nối các phần bằng " + ". Ví dụ: "N + まで", "N1 + より + N2 + のほうが + A", "V-て + ください", "A-い + です", "N + が + あります".
  + "match": phần chữ Nhật trong ĐOẠN BÔI ĐEN khớp với công thức, chép đúng chữ, ví dụ "駅まで".
  + "vi": một câu tiếng Việt ngắn giải thích nghĩa/cách dùng, ví dụ "đến N (giới hạn điểm cuối)".
  Cả trợ từ quan trọng (まで, から, で, に, が…) và đuôi chia (ます, ました, ません, たい…) đều tính là cấu trúc.
- Chỉ dùng chữ Nhật có sẵn trong đoạn bôi đen hoặc dạng gốc của chúng; phần giải thích viết tiếng Việt.
- Không xưng hô, không lời chào.

Trả về JSON thuần (không markdown):
{"vi": "...", "reading": "...", "words": [{"jp": "...", "reading": "...", "vi": "..."}], "grammar": [{"pattern": "...", "match": "...", "vi": "..."}]}`
}

function str(v: unknown, max = 400): string {
  return typeof v === 'string' ? v.trim().slice(0, max) : ''
}

export function parseTranslation(content: string): TranslateResult {
  const cleaned = content.replace(/^```(?:json)?\s*/i, '').replace(/\s*```$/, '').trim()
  let raw: unknown
  try {
    raw = JSON.parse(cleaned)
  } catch {
    throw new TranslateError(502, 'Kết quả dịch không đọc được, thử lại.')
  }
  const obj = (raw ?? {}) as Record<string, unknown>
  const words = Array.isArray(obj.words) ? obj.words : []
  const grammar = Array.isArray(obj.grammar) ? obj.grammar : []
  const result: TranslateResult = {
    vi: str(obj.vi, 1000),
    reading: str(obj.reading, 1000),
    words: words.slice(0, 12).map((w) => {
      const o = (w ?? {}) as Record<string, unknown>
      return { jp: str(o.jp, 40), reading: str(o.reading, 60), vi: str(o.vi, 200) }
    }).filter((w) => w.jp && w.vi),
    grammar: grammar.slice(0, 6).map((g) => {
      const o = (g ?? {}) as Record<string, unknown>
      return { pattern: str(o.pattern, 80), match: str(o.match, 80), vi: str(o.vi, 300) }
    }).filter((g) => g.pattern && g.vi),
  }
  if (!result.vi) throw new TranslateError(502, 'Không dịch được đoạn này, thử lại.')
  return result
}

async function call(apiKey: string, model: string, prompt: string): Promise<Response> {
  return fetch(GROQ_CHAT_URL, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${apiKey}` },
    body: JSON.stringify({
      model,
      messages: [{ role: 'user', content: prompt }],
      temperature: 0.1,
      max_tokens: 2500,
      // gpt-oss là model suy luận: suy luận ít cho nhanh (popup chờ từng giây).
      ...(model.startsWith('openai/gpt-oss') ? { reasoning_effort: 'low' } : {}),
    }),
    signal: AbortSignal.timeout(TIMEOUT_MS),
  })
}

export async function translateJapanese(text: string, context: string): Promise<TranslateResult> {
  const apiKey = process.env.GROQ_API_KEY
  if (!apiKey) throw new TranslateError(500, 'Chưa cấu hình dịch.')

  // Groq đã khai tử llama-3.3-70b-versatile / llama-3.1-8b-instant (16/08/2026).
  const primary = process.env.GROQ_TRANSLATE_MODEL ?? 'openai/gpt-oss-120b'
  const fallback = process.env.GROQ_TRANSLATE_MODEL_FALLBACK ?? 'openai/gpt-oss-20b'
  const prompt = buildPrompt(text, context)

  let res: Response | null = null
  for (const model of [primary, fallback]) {
    try {
      res = await call(apiKey, model, prompt)
    } catch (err) {
      console.error('[translate] Groq request failed:', model, err instanceof Error ? err.name : 'unknown')
      continue
    }
    if (res.ok) break
    console.error('[translate] Groq HTTP', res.status, model, (await res.text()).slice(0, 300))
  }
  if (!res) throw new TranslateError(502, 'Không dịch được (mạng), thử lại.')
  if (!res.ok) {
    if (res.status === 429) throw new TranslateError(429, 'Dịch đang quá tải, thử lại sau ít phút.')
    throw new TranslateError(502, `Không dịch được (Groq ${res.status}), thử lại.`)
  }
  const data = (await res.json()) as { choices?: Array<{ message?: { content?: string } }> }
  return parseTranslation(data.choices?.[0]?.message?.content ?? '')
}
