// POST /kotoba-app/api/correct — { lessons: number[], items: [{ vi, hints?, ref?, user }] }
//   → { items, summary, next } | { error }
//
// Kotoba → Ngữ pháp → Luyện dịch: anh dịch vài câu Việt → Nhật rồi nộp, AI chữa
// từng câu (src/lib/groqCorrect.ts). Cùng guard với /api/translate (same-origin,
// rate limit theo IP), giới hạn số câu và độ dài. Chốt chặn thật là hạn mức chi
// tiêu trên tài khoản Groq.
import { NextResponse } from 'next/server'
import { TranslateError } from '@/lib/groqTranslate'
import { type CorrectInput, MAX_FIELD, MAX_ITEMS, correctTranslations } from '@/lib/groqCorrect'
import { isSameOrigin, takeRateLimit } from '@/lib/sttGuards'

export const runtime = 'nodejs'
// Chữa cả bài mất 10–40 giây (model suy luận); mặc định 10 giây là không đủ.
export const maxDuration = 60

function fail(status: number, error: string) {
  return NextResponse.json({ error }, { status })
}

function text(v: unknown): string {
  return typeof v === 'string' ? v.trim() : ''
}

export async function POST(req: Request) {
  if (!isSameOrigin(req)) return fail(403, 'Không được phép.')
  if (!takeRateLimit(req)) return fail(429, 'Gửi quá nhiều, thử lại sau ít phút.')

  let body: unknown
  try {
    body = await req.json()
  } catch {
    return fail(400, 'Yêu cầu không hợp lệ.')
  }
  const obj = (body ?? {}) as Record<string, unknown>
  const rawItems = Array.isArray(obj.items) ? obj.items : []
  if (rawItems.length === 0) return fail(400, 'Chưa có câu nào.')
  if (rawItems.length > MAX_ITEMS) return fail(413, `Tối đa ${MAX_ITEMS} câu một lần.`)

  const items: CorrectInput[] = []
  for (const it of rawItems) {
    const o = (it ?? {}) as Record<string, unknown>
    const vi = text(o.vi)
    const user = text(o.user)
    const ref = text(o.ref)
    if (!vi) return fail(400, 'Có câu thiếu đề.')
    if (vi.length > MAX_FIELD || user.length > MAX_FIELD || ref.length > MAX_FIELD) {
      return fail(413, 'Có câu quá dài.')
    }
    const hints = Array.isArray(o.hints)
      ? o.hints.map(text).filter(Boolean).slice(0, 6).map((h) => h.slice(0, 40))
      : []
    items.push({ vi, user, ref, hints })
  }
  if (items.every((it) => !it.user)) return fail(400, 'Chưa dịch câu nào.')

  const lessons = Array.isArray(obj.lessons)
    ? obj.lessons.filter((n): n is number => typeof n === 'number').slice(0, 50)
    : []

  try {
    return NextResponse.json(await correctTranslations(items, lessons))
  } catch (err) {
    if (err instanceof TranslateError) return fail(err.status, err.message)
    console.error('[correct] Unexpected error:', err instanceof Error ? err.name : 'unknown')
    return fail(502, 'Không chữa được, thử lại.')
  }
}
