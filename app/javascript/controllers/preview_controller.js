import { Controller } from "@hotwired/stimulus"
import { sessionPageCountProperties, songbookSizeProperties, trackEvent } from "lib/analytics"
import { formatGrid, planLyrics } from "lib/lyric_layout"
import { fillColumn, setStanzaText, splitAtLyricLine } from "lib/lyric_columns"
import { renderSongbook } from "lib/songbook_contents"
import { updateSongbook } from "lib/songbook_update"
import { SettingsStore } from "lib/settings_store"

const SIZE_KEY = "printlyrics-size"
const COLUMNS_KEY = "printlyrics-columns"
const SIZES = ["s", "m", "l", "xl"]

// One print reaches the report twice when the visitor presses the button: the
// control reports it, then `window.print()` raises `beforeprint` and the
// window reports it again. The pair arrives within a few milliseconds, so a
// report this soon after the last one is the same print.
const PRINT_REPORT_GAP_MS = 250

export default class extends Controller {
  static targets = [
    "pageFrame", "pages", "pageSummary", "layoutStatus", "bulkLayoutStatus", "songFormatTitle", "songFormatGroup",
    "dock", "previousSong", "nextSong", "songPosition"
  ]

  connect() {
    this.settings = new SettingsStore()
    const storedSize = this.settings.get(SIZE_KEY, "m")
    const storedColumns = this.settings.get(COLUMNS_KEY, "auto")
    this.defaults = {
      size: SIZES.includes(storedSize) ? storedSize : "m",
      columns: ["1", "2"].includes(storedColumns) ? storedColumns : "auto"
    }
    this.saveQueue = Promise.resolve()
    this.activeSongToken = null
    this.scrollFrame = null
    this.lastPrintReport = 0

    this.songs = this.songSources()
    // Each marked sheet gets a clone of the same template.
    this.mark = this.element.querySelector("template[data-preview-mark]")?.content.firstElementChild.cloneNode(true)

    this.onScroll = this.onScroll.bind(this)
    window.addEventListener("scroll", this.onScroll, { passive: true })
    window.addEventListener("resize", this.onScroll, { passive: true })

    this.refreshAllControls()
    this.renderPages()
  }

  disconnect() {
    window.removeEventListener("scroll", this.onScroll)
    window.removeEventListener("resize", this.onScroll)
    if (this.scrollFrame) window.cancelAnimationFrame(this.scrollFrame)
  }

  // Keep the original stanzas in an inert template. A Turbo snapshot or a
  // reconnect must build from those sources, never from the measured pages
  // where a stanza may already be split across several sheets.
  songSources() {
    let originals = this.element.querySelector("template[data-preview-sources]")
    if (!originals) {
      originals = document.createElement("template")
      originals.dataset.previewSources = ""
      originals.content.append(...this.pagesTarget.querySelectorAll("[data-preview-song]"))
      this.element.append(originals)
    }

    return [...originals.content.children].map((source) => ({
      source,
      token: source.dataset.previewSongToken,
      layoutUrl: source.dataset.previewLayoutUrl,
      size: source.dataset.previewSize || this.defaults.size,
      columns: String(source.dataset.previewColumns || this.defaults.columns),
      title: source.querySelector(".lyric-header h1")?.textContent.trim(),
      artist: source.querySelector(".lyric-header p")?.textContent.trim(),
      header: source.querySelector(".lyric-header")?.cloneNode(true),
      stanzas: [...source.querySelectorAll(".stanza")].map((node) => node.textContent)
    }))
  }

  reorderSongs({ detail: { index, offset } }) {
    const [song] = this.songs.splice(index, 1)
    this.songs.splice(index + offset, 0, song)
    // Turbo restores from the inert sources, which must follow the list too.
    song.source.parentNode.replaceChildren(...this.songs.map((entry) => entry.source))
    this.activeSongToken = null
    this.renderPages()
  }

  stepSong({ params: { offset } }) {
    const index = this.songs.indexOf(this.songFor(this.activeSongToken))
    const song = this.songs[index + offset]
    if (song) document.getElementById(`song-${song.token}`).scrollIntoView()
  }

  setSize(event) {
    this.applyLayout(event, "size")
  }

  setColumns(event) {
    this.applyLayout(event, "columns")
  }

  // A control belongs to one of three scopes: the song the visitor is reading,
  // every song in the set, or the single sheet this page holds. The scoped
  // change repaginates immediately; a songbook change is also saved so a later
  // visit or device prints the same book.
  applyLayout(event, kind) {
    const control = event.currentTarget.closest("[data-preview-layout]")
    if (!control || control.dataset.previewLayout !== kind) return

    const value = event.currentTarget.dataset.previewValue
    const scope = control.dataset.previewLayoutScope

    if (scope === "active") {
      const activeSong = this.songFor(this.activeSongToken)
      if (!activeSong) return

      activeSong[kind] = value
      this.refreshAllControls()
      this.renderPages(activeSong)
      this.saveSongLayout(activeSong)
    } else if (scope === "all") {
      this.songs.forEach((entry) => { entry[kind] = value })
      this.refreshAllControls()
      this.renderPages()
      this.saveAllLayouts(kind, value)
    } else {
      this.defaults[kind] = value
      this.settings.set(kind === "size" ? SIZE_KEY : COLUMNS_KEY, value)
      this.songs.forEach((entry) => { entry[kind] = value })
      this.refreshAllControls()
      this.renderPages()
    }
  }

  // Printing is not only the button. A visitor presses ⌘P, uses the browser's
  // menu, or prints from a share sheet, and none of those pass through this
  // controller. The browser raises `beforeprint` for every one of them, so the
  // report belongs there; the button reports as well because a stubbed or
  // unsupported dialog never raises it, and `PRINT_REPORT_GAP_MS` keeps the one
  // click from counting twice.
  reportPrint() {
    const now = Date.now()
    if (now - this.lastPrintReport < PRINT_REPORT_GAP_MS) return
    this.lastPrintReport = now

    const songbookSize = Number(this.element.dataset.songbookSize || 0)
    const isSet = songbookSize > 0

    trackEvent("Print Dialog Opened", {
      entry_method: isSet ? "songbook" : "print_page",
      ...(isSet ? songbookSizeProperties(songbookSize) : {}),
      ...sessionPageCountProperties()
    })

    // Printing a set is its own event as well as part of every print, so the
    // total stays continuous while the set prints stay countable. The size and
    // `entry_method` ride as properties on the dialog event for the same split.
    if (isSet) trackEvent("Songbook Printed", songbookSizeProperties(songbookSize))
  }

  print() {
    this.reportPrint()

    window.print()
  }

  songFor(token) {
    if (!token) return null

    return this.songs.find((song) => song.token === token)
  }

  saveSongLayout(song) {
    this.queueLayoutSave(song.layoutUrl, { size: song.size, columns: song.columns }, this.layoutStatusTarget)
  }

  // A bulk control changes one dimension. Sending the other dimension too
  // would flatten a set that deliberately mixes it (all one size, some two
  // columns), so only the chosen dimension travels.
  saveAllLayouts(kind, value) {
    this.queueLayoutSave(this.element.dataset.songbookLayoutUrl, { [kind]: value }, this.bulkLayoutStatusTarget)
  }

  // Saves run in the order the visitor made them, so a quick sequence of
  // changes cannot land out of order. A failed save leaves the preview alone
  // and says so rather than claiming a format it could not keep.
  queueLayoutSave(url, layout, status) {
    if (!url || !layout) return

    this.saveQueue = this.saveQueue
      .then(() => updateSongbook(url, layout))
      .then(() => { status.textContent = "" })
      .catch(() => { status.textContent = this.element.dataset.layoutError })
  }

  renderPages(editedSong = null) {
    this.pagesTarget.replaceChildren()

    const heading = this.element.dataset.contentsHeading
    if (heading) {
      renderSongbook(this.pagesTarget, heading, this.songs, (song) => this.renderSong(song))
    } else {
      this.songs.forEach((song) => this.renderSong(song))
    }

    const count = this.pagesTarget.querySelectorAll(".paper").length
    this.pageSummaryTarget.textContent = count === 1 ?
      this.pageSummaryTarget.dataset.onePageLabel :
      this.pageSummaryTarget.dataset.manyPagesLabel.replace("%{count}", count)
    this.fitPagePreview()
    // If a continuation sheet disappeared, keep the next tap on this song.
    if (editedSong && editedSong.pages.at(-1).getBoundingClientRect().bottom < this.viewportReferenceLine()) {
      editedSong.pages.at(-1).scrollIntoView({ block: "center" })
    }
    this.updateActiveSong()
  }

  // Every song starts on a fresh sheet. Best fit chooses one column count
  // for the entire song, including its continuation pages.
  renderSong(song) {
    if (song.token) {
      // Each song starts on a fresh sheet. Reordering or editing a neighbour
      // changes the page numbers, but doesn't require measuring these lines again.
      const { previewSize, previewColumns } = song.source.dataset
      if (song.pages && previewSize === song.size && previewColumns === song.columns) {
        this.pagesTarget.append(...song.pages)
        return
      }
      song.source.dataset.previewSize = song.size
      song.source.dataset.previewColumns = song.columns
    }

    song.pages = []
    const probe = this.appendPage(song, song.header, 1)
    const grid = probe.querySelector(".lyrics")
    for (const text of song.stanzas) this.appendStanza(grid.firstElementChild, text)
    const plan = planLyrics(grid, song.columns)
    probe.remove()
    song.pages = []

    if (plan) this.renderPlan(song, plan, grid.querySelectorAll(".lyric-line"))
    // Font rounding can differ between grid tracks. A single source line
    // taller than a sheet also needs the character-level fallback.
    if (!plan || song.pages.some((sheet) =>
      [...sheet.querySelectorAll(".lyric-column")].some((column) => this.overflows(column)))) {
      song.pages.forEach((sheet) => sheet.remove())
      song.pages = []
      this.flowSong(song, plan?.columns || (song.columns === "2" ? 2 : 1))
    }
    if (song.token) song.pages[0].id = `song-${song.token}`
  }

  renderPlan(song, plan, lines) {
    for (let part = plan; part.count; part = part.next) {
      const page = this.appendPage(song, part === plan ? song.header : null, part.columns)
      const grid = page.querySelector(".lyrics")
      formatGrid(grid, part)
      fillColumn(grid.firstElementChild, lines, part.start, part.middle)
      if (part.columns === 2) fillColumn(grid.lastElementChild, lines, part.middle, part.end)
    }
  }

  flowSong(song, columns) {
    let page = this.appendPage(song, song.header, columns)
    let column = page.querySelector(".lyric-column")
    const advance = () => {
      column = this.nextColumn(page)
      if (!column) {
        page = this.appendPage(song, null, columns)
        column = page.querySelector(".lyric-column")
      }
      return column
    }

    song.stanzas.forEach((text) => {
      const stanza = this.appendStanza(column, text)
      if (!this.overflows(column)) return

      // Move a whole stanza when possible. An oversized first stanza must
      // start under its title instead of leaving a sheet with just a heading.
      if (column.childElementCount > 1) {
        stanza.remove()
        advance().append(stanza)
      }
      this.splitOversizedStanza(stanza, advance)
    })
  }

  appendPage(song, header, columns) {
    const paper = document.createElement("article")
    paper.className = `paper size-${song.size}`
    paper.dataset.previewPage = ""
    if (song.token) paper.dataset.previewSongToken = song.token
    if (header) paper.append(header.cloneNode(true))

    const lyrics = document.createElement("div")
    lyrics.className = `lyrics cols-${columns}`
    for (let index = 0; index < columns; index++) {
      const column = document.createElement("div")
      column.className = "lyric-column"
      lyrics.append(column)
    }
    paper.append(lyrics)
    if (this.mark) paper.append(this.mark.cloneNode(true))
    this.pagesTarget.append(paper)
    song.pages.push(paper)
    return paper
  }

  nextColumn(page) {
    const columns = [...page.querySelectorAll(".lyric-column")]
    return columns.find((column) => column.childElementCount === 0)
  }

  splitOversizedStanza(stanza, nextColumn) {
    while (this.overflows(stanza.parentElement)) {
      const continuation = splitAtLyricLine(stanza)
      if (continuation) {
        nextColumn().append(continuation)
        stanza = continuation
        continue
      }

      // An individual line taller than a column needs a character fit,
      // preferably ending on a word boundary.
      const remaining = stanza.textContent
      if (remaining.length <= 1) return
      let low = 1
      let high = remaining.length

      while (low < high) {
        const midpoint = Math.ceil((low + high) / 2)
        setStanzaText(stanza, remaining.slice(0, midpoint))
        if (this.overflows(stanza.parentElement)) high = midpoint - 1
        else low = midpoint
      }

      let splitAt = Math.max(1, low)
      const naturalBreak = Math.max(
        remaining.lastIndexOf("\n", splitAt),
        remaining.lastIndexOf(" ", splitAt)
      )
      if (naturalBreak >= splitAt / 2) splitAt = naturalBreak + 1

      setStanzaText(stanza, remaining.slice(0, splitAt).trimEnd())
      stanza = this.appendStanza(nextColumn(), remaining.slice(splitAt).trimStart())
    }
  }

  appendStanza(column, text) {
    const stanza = document.createElement("section")
    stanza.className = "stanza"
    column.append(stanza)
    setStanzaText(stanza, text)
    return stanza
  }

  overflows(column) {
    return column.scrollHeight > column.clientHeight + 1
  }

  onScroll() {
    if (this.scrollFrame) return

    this.scrollFrame = window.requestAnimationFrame(() => {
      this.scrollFrame = null
      this.updateActiveSong()
    })
  }

  // The dock follows the sheet under the fixed control bar rather than the
  // scroll position of the track list above it. When the visitor is above the
  // paper, the first song is the one they are about to read.
  updateActiveSong() {
    if (!this.hasSongFormatTitleTarget) return

    const line = this.viewportReferenceLine()
    // On a phone, keep the book-wide controls and the list clear until the
    // visitor scrolls to the paper, even on a tall screen with a short list.
    const reading = this.songs[0].pages[0].getBoundingClientRect().top <= window.innerHeight / 3
    this.dockTarget.classList.toggle("is-reading", reading)
    if (!reading && window.matchMedia("(max-width: 700px)").matches) {
      if (this.activeSongToken) {
        this.activeSongToken = null
        this.refreshBinder()
      }
      return
    }

    let song = this.songs[0]
    for (const entry of this.songs) {
      if (entry.pages[0].getBoundingClientRect().top <= line) song = entry
      else break
    }

    if (song.token === this.activeSongToken) return
    this.activeSongToken = song.token

    const index = this.songs.indexOf(song)
    this.songPositionTarget.textContent = this.songPositionTarget.dataset.label.replace("%{position}", index + 1)
    if (this.hasPreviousSongTarget) {
      this.previousSongTarget.disabled = index === 0
      this.nextSongTarget.disabled = index === this.songs.length - 1
    }
    this.songFormatTitleTarget.textContent = song.title
    if (this.hasSongFormatGroupTarget) {
      const template = this.songFormatGroupTarget.dataset.previewLabelTemplate
      if (template) {
        this.songFormatGroupTarget.setAttribute("aria-label", template.replace("%{title}", () => song.title))
      }
    }
    this.refreshActiveControls()
    this.refreshBinder()
  }

  // The binder is an index, so the card for the song in view says so without
  // colour alone. The hidden status text carries the same message for a reader
  // who cannot see the accent edge.
  refreshBinder() {
    this.element.querySelectorAll("[data-preview-binder-song]").forEach((card) => {
      const isCurrent = card.dataset.previewBinderSong === this.activeSongToken
      card.classList.toggle("is-current", isCurrent)

      const link = card.querySelector(".songbook-track-link")
      if (link) {
        if (isCurrent) link.setAttribute("aria-current", "location")
        else link.removeAttribute("aria-current")
      }

      const status = card.querySelector("[data-preview-binder-status]")
      if (status) status.hidden = !isCurrent
    })
  }

  // The song occupying the middle of the viewport is the one being read. A line
  // just under the fixed bar would keep the previous song active while its last
  // lines sat at the top of the screen after the next song had filled it.
  viewportReferenceLine() {
    return window.innerHeight / 2
  }

  // Controls show the value in force. On a set, a bulk control is active only
  // when every song agrees; a mixed set leaves both options unselected, and
  // choosing one applies it to the whole book. The dock shows the song the
  // visitor is currently reading.
  refreshAllControls() {
    this.refreshBulkControls()
    this.refreshActiveControls()

    this.element.querySelectorAll("[data-preview-binder-song]").forEach((card) => {
      const song = this.songFor(card.dataset.previewBinderSong)
      if (!song) return

      const { oneColumnLabel, twoColumnLabel, bestFitLabel } = this.element.dataset
      const label = { 1: oneColumnLabel, 2: twoColumnLabel, auto: bestFitLabel }[song.columns]
      const summary = card.querySelector("[data-preview-binder-format]")
      summary.textContent = label.replace("%{size}", song.size.toUpperCase())
    })
  }

  refreshBulkControls() {
    this.element
      .querySelectorAll("[data-preview-layout]")
      .forEach((control) => {
        if (control.dataset.previewLayoutScope === "active") return

        const values = this.songs.map((song) => String(song[control.dataset.previewLayout]))
        const allAgree = values.length > 0 && values.every((value) => value === values[0])
        this.refreshControl(control, allAgree ? values[0] : null)
      })
  }

  refreshActiveControls() {
    const song = this.songFor(this.activeSongToken)
    this.element
      .querySelectorAll("[data-preview-layout-scope='active']")
      .forEach((control) => {
        this.refreshControl(control, song ? song[control.dataset.previewLayout] : null)
      })
  }

  refreshControl(control, activeValue) {
    control.querySelectorAll("button[data-preview-value]").forEach((button) => {
      const isActive = button.dataset.previewValue === String(activeValue)
      button.classList.toggle("is-active", isActive)
      button.setAttribute("aria-pressed", isActive)
    })
  }

  fitPagePreview() {
    if (window.matchMedia("print").matches) return

    const page = this.pagesTarget.firstElementChild
    if (!page || this.pageFrameTarget.clientWidth >= page.offsetWidth) {
      this.pagesTarget.style.removeProperty("--preview-scale")
      this.pageFrameTarget.style.removeProperty("height")
      return
    }

    const scale = this.pageFrameTarget.clientWidth / page.offsetWidth
    this.pagesTarget.style.setProperty("--preview-scale", scale)
    this.pageFrameTarget.style.height = `${this.pagesTarget.scrollHeight * scale}px`
  }

  restorePagePreview() {
    // The print attempt is over, so the next `beforeprint` is a new one and not
    // the half of a click this controller already reported.
    this.lastPrintReport = 0
    window.requestAnimationFrame(() => this.fitPagePreview())
  }
}
