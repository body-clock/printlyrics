// Work in unscaled CSS pixels. A phone shrinks the preview with a transform,
// but the print layout and the space reserved for rounding must stay the same.
const CLEARANCE = 2
const SHARES = [50, 51, 49, 52, 48, 53, 47, 54, 46]

export function formatGrid(grid, { columns, share, narrow, compact = false }) {
  grid.className = `lyrics cols-${columns}`
  grid.classList.toggle("is-narrow", narrow)
  grid.classList.toggle("is-compact", compact)
  grid.style.gridTemplateColumns = share === 50 ? "" : `${share}fr ${100 - share}fr`
}

function height(element) {
  return parseFloat(getComputedStyle(element).height)
}

// Each width needs just one browser layout. Prefix sums then give the height
// of any run of source lines without moving them around in the DOM.
function measure(grid, lines, columns, narrow, lineHeight) {
  const widths = new Map()
  for (const share of columns === 1 ? [50] : SHARES) {
    formatGrid(grid, { columns, share, narrow })
    const sums = [0]
    let wraps = false
    for (const line of lines) {
      const h = height(line)
      sums.push(sums.at(-1) + h)
      if (h > lineHeight + 1) wraps = true
    }
    widths.set(share, sums)
    if (share === 50 && !wraps) break
  }
  return widths
}

// A normal verse is indivisible. For a block taller than a column, include
// the original newlines as possible breaks without adding stanza spacing.
function boundaries(starts, sums, capacity) {
  const points = [{ line: 0, stanza: 0 }]
  for (let i = 1; i < starts.length; i++) {
    const end = starts[i]
    const start = starts[i - 1]
    if (sums[end] - sums[start] > capacity) {
      for (let line = start + 1; line < end; line++) {
        points.push({ line, stanza: i - 1, inside: true })
      }
    }
    points.push({ line: end, stanza: i })
  }
  return points
}

// Keep the best suffix beginning at each legal break. Page count always
// wins. Within that budget prefer fewer wraps, intact verses, similar column
// heights and an even distribution of spare space across the song.
function paginate(measurements, widths, columns, narrow, compact) {
  const { starts, first, continuation, lineHeight, gap, compactGap } = measurements
  const spacing = compact ? compactGap : gap
  const points = boundaries(starts, widths.get(50), first)
  const last = points.length - 1
  const best = []
  best[last] = { count: 0, cost: 0 }

  function used(sums, from, to) {
    const gaps = to.stanza - from.stanza - (to.inside ? 0 : 1)
    return sums[to.line] - sums[from.line] + gaps * spacing
  }

  for (let i = last - 1; i >= 0; i--) {
    const capacity = i === 0 ? first : continuation
    for (const [share, left] of widths) {
      const right = widths.get(100 - share)
      for (let j = i + 1; j <= last; j++) {
        const a = used(left, points[i], points[j])
        if (a > capacity) break
        if (columns === 2 && j === last && j > i + 1) break

        const two = columns === 2 && j < last
        for (let k = two ? j + 1 : j; k <= (two ? last : j); k++) {
          const b = two ? used(right, points[j], points[k]) : 0
          if (b > capacity) break
          const tail = best[k]
          if (!tail || (best[i] && tail.count + 1 > best[i].count)) continue

          const textHeight = left[points[j].line] - left[points[i].line] +
            right[points[k].line] - right[points[j].line]
          const imbalance = columns === 2 ? Math.abs(a - b) / lineHeight : 0
          const unused = 1 - (a + b) / (capacity * columns)
          const splits = (points[j].inside ? 1 : 0) + (two && points[k].inside ? 1 : 0)
          // Score in lyric rows. Saving a row is worth four rows of column
          // imbalance. Square unused space to discourage nearly empty sheets.
          const cost = tail.cost + textHeight / lineHeight + imbalance / 4 + 10 * unused ** 2 +
            4 * splits + Math.abs(share - 50) / 100
          if (best[i]?.count === tail.count + 1 && cost >= best[i].cost - 0.001) continue
          best[i] = {
            count: tail.count + 1, cost, columns, share, narrow, compact,
            start: points[i].line, middle: points[j].line, end: points[k].line, next: tail
          }
        }
      }
    }
  }
  return best[0]
}

// Keep the regular gutter unless narrowing saves paper, avoids compact
// spacing, or improves the layout by at least half a lyric row.
function preferNarrow(plan, regular) {
  if (!plan) return false
  if (plan.count !== regular.count) return plan.count < regular.count
  if (plan.compact !== regular.compact) return !plan.compact
  return plan.cost + 0.5 < regular.cost
}

function choose(measurements, columns) {
  const { grid, lines, lineHeight } = measurements
  let best
  for (const narrow of [false, true]) {
    const widths = measure(grid, lines, columns, narrow, lineHeight)
    let plan = paginate(measurements, widths, columns, narrow, false)
    if (plan?.count > 1 && measurements.gap) {
      const compact = paginate(measurements, widths, columns, narrow, true)
      if (compact?.count < plan.count) plan = compact
    }
    if (!best || preferNarrow(plan, best)) best = plan
    if (columns === 1 || widths.size === 1) break
  }
  return best
}

export function planLyrics(grid, mode) {
  const column = grid.firstElementChild
  const stanzas = [...column.children]
  const lines = [...column.querySelectorAll(".lyric-line")]
  const starts = [0]
  for (const stanza of stanzas) starts.push(starts.at(-1) + stanza.childElementCount)
  const header = grid.previousElementSibling
  const first = height(grid) - CLEARANCE
  if (header) header.hidden = true
  const continuation = height(grid) - CLEARANCE
  if (header) header.hidden = false
  const gap = parseFloat(getComputedStyle(stanzas[0]).marginBottom)
  grid.classList.add("is-compact")
  const compactGap = parseFloat(getComputedStyle(stanzas[0]).marginBottom)
  const measurements = {
    grid, lines, starts, first, continuation, gap, compactGap,
    lineHeight: parseFloat(getComputedStyle(grid).lineHeight)
  }

  if (mode !== "auto") return choose(measurements, Number(mode))
  const single = choose(measurements, 1)
  if (single?.count === 1) return single
  const double = choose(measurements, 2)
  return double && (!single || double.count < single.count) ? double : single
}
