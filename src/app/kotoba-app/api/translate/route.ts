// POST /kotoba-app/api/translate — { text, context? } → { vi, reading, words, grammar } | { error }
//
// Kotoba gọi khi bôi đen một cụm/đoạn lúc chữa đề thi thử (một từ có trong kho
// Minna thì app tra offline, không gọi tới đây). Route công khai, tiêu quota
// GROQ_API_KEY: chặn giống /api/stt (same-origin, rate limit theo IP) và giới
// hạn độ dài. Chốt chặn thật vẫn là hạn mức chi tiêu trên tài khoản Groq.
import { NextResponse } from 'next/server'
import { MAX_CONTEXT, MAX_TEXT, TranslateError, translateJapanese } from '@/lib/groqTranslate'
import { isSameOrigin, takeRateLimit } from '@/lib/sttGuards'

export const runtime = 'nodejs'

function fail(status: number, error: string) {
  return NextResponse.json({ error }, { status })
}

const JAPANESE = /[぀-ヿ㐀-鿿ｦ-ﾟ]/

export async function POST(req: Request) {
  if (!isSameOrigin(req)) return fail(403, 'Không được phép.')
  if (!takeRateLimit(req)) return fail(429, 'Tra quá nhiều, thử lại sau ít phút.')

  let body: unknown
  try {
    body = await req.json()
  } catch {
    return fail(400, 'Yêu cầu không hợp lệ.')
  }
  const obj = (body ?? {}) as Record<string, unknown>
  const text = typeof obj.text === 'string' ? obj.text.trim() : ''
  const context = typeof obj.context === 'string' ? obj.context.trim().slice(0, MAX_CONTEXT) : ''
  if (!text) return fail(400, 'Chưa có đoạn cần dịch.')
  if (text.length > MAX_TEXT) return fail(413, 'Đoạn bôi đen quá dài.')
  if (!JAPANESE.test(text)) return fail(400, 'Đoạn này không có chữ Nhật.')

  try {
    return NextResponse.json(await translateJapanese(text, context))
  } catch (err) {
    if (err instanceof TranslateError) return fail(err.status, err.message)
    console.error('[translate] Unexpected error:', err instanceof Error ? err.name : 'unknown')
    return fail(502, 'Không dịch được, thử lại.')
  }
}
