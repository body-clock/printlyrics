import { formatGrid, planLyrics } from "lib/lyric_layout"
import { fillColumn, setStanzaText, splitAtLyricLine } from "lib/lyric_columns"

// Each song starts on a fresh sheet. A neighbouring edit may change its
// page numbers without changing the layout of the song itself.
export class SongPages {
  constructor(song, container, mark) {
    this.song = song
    this.container = container
    this.mark = mark
  }

  render() {
    const { token, source, size, columns } = this.song
    if (this.canReusePages()) return this.container.append(...this.song.pages)

    if (token) Object.assign(source.dataset, { previewSize: size, previewColumns: columns })
    this.song.pages = []
    const { plan, lines } = this.measure()
    if (plan) this.renderPlan(plan, lines)
    if (!plan || this.song.pages.some(pageOverflows)) this.flowSong(plan)
    if (token) this.song.pages[0].id = `song-${token}`
  }

  canReusePages() {
    const { token, source, pages, size, columns } = this.song
    return token && pages && source.dataset.previewSize === size && source.dataset.previewColumns === columns
  }

  measure() {
    const probe = this.buildPage(this.song.header, 1)
    this.container.append(probe)
    const grid = probe.querySelector(".lyrics")
    for (const text of this.song.stanzas) appendStanza(grid.firstElementChild, text)
    const plan = planLyrics(grid, this.song.columns)
    probe.remove()
    return { plan, lines: grid.querySelectorAll(".lyric-line") }
  }

  renderPlan(plan, lines) {
    for (let part = plan; part.count; part = part.next) {
      const page = this.appendPage(part.columns)
      const grid = page.querySelector(".lyrics")
      formatGrid(grid, part)
      fillColumn(grid.firstElementChild, lines, part.start, part.middle)
      if (part.columns === 2) fillColumn(grid.lastElementChild, lines, part.middle, part.end)
    }
  }

  // Grid rounding or a single line taller than a sheet can defeat the plan.
  // In that case, lay out the song one stanza at a time in the live columns.
  flowSong(plan) {
    this.song.pages.forEach((page) => page.remove())
    this.song.pages = []
    const columns = plan?.columns || (this.song.columns === "2" ? 2 : 1)
    this.column = this.appendPage(columns).querySelector(".lyric-column")
    for (const text of this.song.stanzas) this.flowStanza(text, columns)
  }

  flowStanza(text, columns) {
    const stanza = appendStanza(this.column, text)
    if (!overflows(this.column)) return

    // Move a whole stanza when possible, but never leave just the heading.
    if (this.column.childElementCount > 1) {
      stanza.remove()
      this.advance(columns).append(stanza)
    }
    this.splitOversizedStanza(stanza, columns)
  }

  advance(columns) {
    const page = this.song.pages.at(-1)
    const available = [...page.querySelectorAll(".lyric-column")].find((column) => !column.childElementCount)
    this.column = available || this.appendPage(columns).querySelector(".lyric-column")
    return this.column
  }

  splitOversizedStanza(stanza, columns) {
    while (overflows(this.column)) {
      const continuation = splitAtLyricLine(stanza) || splitLongLine(stanza)
      if (!continuation) return

      this.advance(columns).append(continuation)
      stanza = continuation
    }
  }

  appendPage(columns) {
    const paper = this.buildPage(this.song.pages.length ? null : this.song.header, columns)
    this.container.append(paper)
    this.song.pages.push(paper)
    return paper
  }

  buildPage(header, columns) {
    const paper = document.createElement("article")
    paper.className = `paper size-${this.song.size}`
    paper.dataset.previewPage = ""
    if (this.song.token) paper.dataset.previewSongToken = this.song.token
    if (header) paper.append(header.cloneNode(true))
    paper.append(lyricGrid(columns))
    if (this.mark) paper.append(this.mark.cloneNode(true))
    return paper
  }
}

function lyricGrid(columns) {
  const grid = document.createElement("div")
  grid.className = `lyrics cols-${columns}`
  for (let index = 0; index < columns; index++) {
    const column = document.createElement("div")
    column.className = "lyric-column"
    grid.append(column)
  }
  return grid
}

function appendStanza(column, text) {
  const stanza = document.createElement("section")
  stanza.className = "stanza"
  column.append(stanza)
  setStanzaText(stanza, text)
  return stanza
}

function pageOverflows(sheet) {
  return [...sheet.querySelectorAll(".lyric-column")].some(overflows)
}

function overflows(column) {
  return column.scrollHeight > column.clientHeight + 1
}

// Split a line taller than the column, preferably at a word boundary.
function splitLongLine(stanza) {
  const text = stanza.textContent
  if (text.length <= 1) return

  const split = wordBoundary(text, fittingLength(stanza, text))
  setStanzaText(stanza, text.slice(0, split).trimEnd())
  const continuation = stanza.cloneNode(false)
  setStanzaText(continuation, text.slice(split).trimStart())
  return continuation
}

function wordBoundary(text, limit) {
  const space = Math.max(text.lastIndexOf("\n", limit), text.lastIndexOf(" ", limit))
  return space >= limit / 2 ? space + 1 : limit
}

function fittingLength(stanza, text) {
  let low = 1, high = text.length
  while (low < high) {
    const midpoint = Math.ceil((low + high) / 2)
    setStanzaText(stanza, text.slice(0, midpoint))
    if (overflows(stanza.parentElement)) high = midpoint - 1
    else low = midpoint
  }
  return low
}
