import { it } from 'vitest'
import { writeFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { recognizeDates, recognizeTags, recognizeTimes, taskTitle } from '../../src/projects/smartInput'

/**
 * Records what the current app understands in made-up task text, so the native app can be checked
 * against it. STASH_INPUT_CASES, STASH_INPUT_SEED and STASH_INPUT_OUT produce a larger private run.
 */
const cases = Number(process.env.STASH_INPUT_CASES ?? 1500)
const seed = Number(process.env.STASH_INPUT_SEED ?? 20261223)
const out = process.env.STASH_INPUT_OUT ?? resolve('fixtures/tasks/input.json')

let state = seed >>> 0
const int = (n: number) => {
  state = (state + 0x6d2b79f5) >>> 0
  let t = state
  t = Math.imul(t ^ (t >>> 15), t | 1)
  t ^= t + Math.imul(t ^ (t >>> 7), t | 61)
  return Math.floor((((t ^ (t >>> 14)) >>> 0) / 4294967296) * n)
}
const pick = (list: string[]) => list[int(list.length)]
const words = 'call|the plumber|send report|café|naïve|🙂 party|may|march|Marathon|read p. 12|v2.0|a/b|Sat|3 items|and|not|to|from|between|until|stop|drop|remind me|every|each|other|next|due|on|by|at|in|-|–|,|.|(|)|@|@home|2|10'.split('|')
const dates = 'today|tomorrow|tod|td|tmr|TODAY|Tuesday|next Tuesday|this fri|next wed|sunday|sat|in 2 days|in 3 weeks|2 weeks later|1 month later|in 1 year|next week|next month|next year|2026-12-05|2027-02-29|2026-13-01|Nov 12|6 March|Mar. 6th, 2028|31 Apr|Feb 29|29 feb 2028|dec 1st|1st dec 2030|on friday|due mon|by friday|due by 5 jan|stop by tomorrow|every monday|every other day|not today'.split('|')
const times = '3pm|3 pm|12am|12 PM|15:00|9:30am|25:00|13pm|0:15|@2pm|at 5pm|at 17:45|by 6pm|due by 9:00|3pm-4pm|3pm to 4pm|from 9am until 11:30am|22:00–01:00|3pm-3pm|7:60|1:2'.split('|')
const tags = '#home|#Work|#123|#a1|##x|#urgent!|#tâche|x#y|#one,two|#'.split('|')
const references = ['2026-11-03', '2026-12-31', '2028-02-29', '2027-01-31', '2026-02-28', '9999-12-30']

it('writes input.json', () => {
  const recorded = Array.from({ length: cases }, () => {
    const parts = Array.from({ length: 1 + int(6) }, () =>
      pick([words, words, dates, dates, times, tags][int(6)]),
    )
    const text = parts.reduce((all, part) => all + pick([' ', ' ', ' ', ' ', '  ', '', ', ']) + part)
    const today = pick(references)
    const span = (m: { start: number; end: number }) => [m.start, m.end]
    const foundDates = recognizeDates(text, today)
    const foundTimes = recognizeTimes(text)
    const foundTags = recognizeTags(text)
    // The composer removes one date, one time and every tag from the title.
    const used = [foundDates.at(-1), foundTimes.at(-1), ...foundTags].filter((m) => !!m)
    const overlaps = used.some((a) => used.some((b) => a !== b && a.start < b.end && b.start < a.end))
    return {
      text,
      today,
      dates: foundDates.map((m) => [...span(m), m.date]),
      times: foundTimes.map((m) => [...span(m), m.time, m.endTime ?? null]),
      tags: foundTags.map((m) => [...span(m), m.tag]),
      title: overlaps ? null : taskTitle(text, used),
    }
  })
  writeFileSync(out, '[\n' + recorded.map((c) => JSON.stringify(c)).join(',\n') + '\n]\n')
})
