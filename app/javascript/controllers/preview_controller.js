import { Controller } from "@hotwired/stimulus"
import { sessionPageCountProperties, songbookSizeProperties, trackEvent } from "lib/analytics"
import { SongPages } from "controllers/preview/song_pages"
import { renderSongbook } from "lib/songbook_contents"
import { updateSongbook } from "lib/songbook_update"
import { SettingsStore } from "lib/settings_store"

const SIZE_KEY = "printlyrics-size"
const SIZES = ["s", "m", "l", "xl"]

// One print reaches the report more than once. The control reports it, then
// `window.print()` raises `beforeprint`. Production events from iOS and macOS
// repeat within a second or two, sometimes after `afterprint`, while only two
// of 1,844 Windows prints came within three seconds of another. A report this
// soon after the last one is the same print.
const PRINT_REPORT_GAP_MS = 3000

export default class extends Controller {
  static targets = [
    "pageFrame", "pages", "pageSummary", "layoutStatus", "bulkLayoutStatus", "songFormatTitle", "songFormatGroup",
    "dock", "previousSong", "nextSong", "songPosition"
  ]

  connect() {
    this.settings = new SettingsStore()
    this.saveQueue = Promise.resolve()
    this.activeSongToken = null
    this.lastPrintReport = 0
    this.loadSources()
    this.watchScroll()
    this.refreshAllControls()
    this.renderPages()
  }

  watchScroll() {
    this.scrollFrame = null
    this.onScroll = this.onScroll.bind(this)
    window.addEventListener("scroll", this.onScroll, { passive: true })
    window.addEventListener("resize", this.onScroll, { passive: true })
  }

  disconnect() {
    window.removeEventListener("scroll", this.onScroll)
    window.removeEventListener("resize", this.onScroll)
    if (this.scrollFrame) window.cancelAnimationFrame(this.scrollFrame)
  }

  loadSources() {
    const template = this.element.querySelector("template[data-preview-sources]") || this.storeOriginals()
    const defaults = this.layoutDefaults()
    this.songs = Array.from(template.content.children, (source) => this.readSong(source, defaults))
    // Each marked sheet gets a clone of the same template.
    this.mark = this.element.querySelector("template[data-preview-mark]")?.content.firstElementChild
  }

  layoutDefaults() {
    const size = this.settings.get(SIZE_KEY, "m")
    const { columnsKey } = this.element.dataset
    const columns = columnsKey && this.settings.get(columnsKey)
    return {
      size: SIZES.includes(size) ? size : "m",
      columns: ["1", "2"].includes(columns) ? columns : "auto"
    }
  }

  // Turbo snapshots must retain the originals, not the paginated stanzas.
  storeOriginals() {
    const originals = document.createElement("template")
    originals.dataset.previewSources = ""
    originals.content.append(...this.pagesTarget.querySelectorAll("[data-preview-song]"))
    this.element.append(originals)
    return originals
  }

  readSong(source, defaults) {
    const { previewSongToken, previewLayoutUrl, previewSize, previewColumns } = source.dataset
    return {
      source, token: previewSongToken, layoutUrl: previewLayoutUrl,
      size: previewSize || defaults.size,
      columns: previewColumns || defaults.columns,
      ...this.songContent(source)
    }
  }

  songContent(source) {
    return {
      title: source.querySelector(".lyric-header h1")?.textContent.trim(),
      artist: source.querySelector(".lyric-header p")?.textContent.trim(),
      header: source.querySelector(".lyric-header")?.cloneNode(true),
      stanzas: [...source.querySelectorAll(".stanza")].map((node) => node.textContent)
    }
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

    if (scope === "active") return this.formatActiveSong(kind, value)

    if (scope !== "all") this.rememberSheetLayout(kind, value)
    this.formatSongs(kind, value)
    if (scope === "all") this.saveAllLayouts(kind, value)
  }

  // Text size follows the reader. A column override belongs to just this sheet.
  rememberSheetLayout(kind, value) {
    if (kind === "size") return this.settings.set(SIZE_KEY, value)

    const { columnsKey } = this.element.dataset
    if (value === "auto") this.settings.remove(columnsKey)
    else this.settings.set(columnsKey, value)
  }

  formatSongs(kind, value) {
    this.songs.forEach((entry) => { entry[kind] = value })
    this.refreshAllControls()
    this.renderPages()
  }

  formatActiveSong(kind, value) {
    const song = this.songFor(this.activeSongToken)
    if (!song) return

    song[kind] = value
    this.refreshAllControls()
    this.renderPages(song)
    this.saveSongLayout(song)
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
    this.trackPrintDialog(songbookSize)
    // Count set prints separately while keeping the total continuous.
    if (songbookSize > 0) trackEvent("Songbook Printed", songbookSizeProperties(songbookSize))
  }

  trackPrintDialog(songbookSize) {
    const isSet = songbookSize > 0
    trackEvent("Print Dialog Opened", {
      entry_method: isSet ? "songbook" : "print_page",
      ...(isSet ? songbookSizeProperties(songbookSize) : {}),
      ...sessionPageCountProperties()
    })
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
    this.renderSheets()
    this.updatePageSummary()
    this.fitPagePreview()
    if (editedSong) this.keepSongInView(editedSong)
    this.updateActiveSong()
  }

  renderSheets() {
    const pages = this.pagesTarget
    pages.replaceChildren()
    const heading = this.element.dataset.contentsHeading
    const render = (song) => new SongPages(song, pages, this.mark).render()
    if (heading) renderSongbook(pages, heading, this.songs, render)
    else this.songs.forEach(render)
  }

  updatePageSummary() {
    const count = this.pagesTarget.querySelectorAll(".paper").length
    const summary = this.pageSummaryTarget
    summary.textContent = count === 1 ?
      summary.dataset.onePageLabel :
      summary.dataset.manyPagesLabel.replace("%{count}", count)
  }

  // If a continuation sheet disappeared, keep the next tap on this song.
  keepSongInView(song) {
    const lastPage = song.pages.at(-1)
    if (lastPage.getBoundingClientRect().bottom < this.viewportReferenceLine()) {
      lastPage.scrollIntoView({ block: "center" })
    }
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

    const song = this.songInView()
    const token = song?.token ?? null
    if (token === this.activeSongToken) return

    this.activeSongToken = token
    if (song) this.updateDock(song)
    this.refreshBinder()
  }

  songInView() {
    // On a phone, keep the book-wide controls clear until the paper comes into view.
    const reading = this.songs[0].pages[0].getBoundingClientRect().top <= window.innerHeight / 3
    this.dockTarget.classList.toggle("is-reading", reading)
    if (!reading && window.matchMedia("(max-width: 700px)").matches) return

    return this.songAt(this.viewportReferenceLine())
  }

  songAt(line) {
    let song = this.songs[0]
    for (const entry of this.songs) {
      if (entry.pages[0].getBoundingClientRect().top > line) break
      song = entry
    }
    return song
  }

  updateDock(song) {
    const index = this.songs.indexOf(song)
    this.songPositionTarget.textContent = this.songPositionTarget.dataset.label.replace("%{position}", index + 1)
    if (this.hasPreviousSongTarget) {
      this.previousSongTarget.disabled = index === 0
      this.nextSongTarget.disabled = index === this.songs.length - 1
    }
    this.updateDockTitle(song.title)
    this.refreshActiveControls()
  }

  updateDockTitle(title) {
    this.songFormatTitleTarget.textContent = title
    if (!this.hasSongFormatGroupTarget) return

    const template = this.songFormatGroupTarget.dataset.previewLabelTemplate
    if (template) this.songFormatGroupTarget.setAttribute("aria-label", template.replace("%{title}", () => title))
  }

  // The binder is an index, so the card for the song in view says so without
  // colour alone. The hidden status text carries the same message for a reader
  // who cannot see the accent edge.
  refreshBinder() {
    this.element.querySelectorAll("[data-preview-binder-song]").forEach((card) => {
      this.markCurrentSong(card, card.dataset.previewBinderSong === this.activeSongToken)
    })
  }

  markCurrentSong(card, isCurrent) {
    card.classList.toggle("is-current", isCurrent)
    const link = card.querySelector(".songbook-track-link")
    if (isCurrent) link?.setAttribute("aria-current", "location")
    else link?.removeAttribute("aria-current")

    const status = card.querySelector("[data-preview-binder-status]")
    if (status) status.hidden = !isCurrent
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
      if (song) this.refreshFormatSummary(card, song)
    })
  }

  refreshFormatSummary(card, song) {
    const { oneColumnLabel, twoColumnLabel, bestFitLabel } = this.element.dataset
    const label = { 1: oneColumnLabel, 2: twoColumnLabel, auto: bestFitLabel }[song.columns]
    const summary = card.querySelector("[data-preview-binder-format]")
    summary.textContent = label.replace("%{size}", song.size.toUpperCase())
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
    if (!page || this.pageFrameTarget.clientWidth >= page.offsetWidth) return this.resetScale()

    const scale = this.pageFrameTarget.clientWidth / page.offsetWidth
    this.pagesTarget.style.setProperty("--preview-scale", scale)
    this.pageFrameTarget.style.height = `${this.pagesTarget.scrollHeight * scale}px`
  }

  resetScale() {
    this.pagesTarget.style.removeProperty("--preview-scale")
    this.pageFrameTarget.style.removeProperty("height")
  }

  restorePagePreview() {
    window.requestAnimationFrame(() => this.fitPagePreview())
  }
}
