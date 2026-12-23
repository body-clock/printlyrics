import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"
import { analyticsProperties, trackEvent } from "lib/analytics"
import { rememberReportedResponse } from "lib/reported_events"

// The lyric source is shared, so a list is looked up one song at a time and a
// server that is busy with another list is asked again rather than queued on.
const GAP_MS = 400
const BUSY_MS = 700
const MAX_CONSECUTIVE_FAILURES = 3

export default class extends Controller {
  static targets = ["pending", "status", "summary"]
  static values = { done: String, paused: String }

  connect() {
    this.asked = new Set()
    this.request = new AbortController()
    this.run()
  }

  disconnect() {
    this.request.abort()
    this.request = null
  }

  // A reworded line comes back pending under the same id.
  pendingTargetConnected(song) {
    if (!this.request) return

    this.asked.delete(song.id)
    this.run()
  }

  resume() {
    this.asked.clear()
    this.run()
  }

  answered(event) {
    this.answeredSong = event.target.closest(".setlist-song")?.id
  }

  // Answering a line replaces the control that had focus, so the new line takes it.
  keepFocus(event) {
    const id = event.target.target
    if (!id || id !== this.answeredSong) return

    this.answeredSong = null
    const { render } = event.detail
    event.detail.render = async (stream) => {
      await render(stream)
      document.getElementById(id)?.focus()
    }
  }

  async run() {
    if (this.running || !this.nextSong) return

    const { signal } = this.request
    this.running = true
    this.element.classList.remove("is-paused")
    this.statusTarget.textContent = ""
    let failed = 0
    let consecutive = 0

    try {
      for (let song = this.nextSong; song && consecutive < MAX_CONSECUTIVE_FAILURES; song = this.nextSong) {
        this.asked.add(song.id)
        const found = await this.match(song.dataset.matchUrl, signal)
        if (signal.aborted) return

        failed += found ? 0 : 1
        consecutive = found ? 0 : consecutive + 1
        await pause(GAP_MS)
        if (signal.aborted) return
      }
    } finally {
      this.running = false
    }

    this.element.classList.toggle("is-paused", failed > 0)
    this.statusTarget.textContent = failed > 0 ? this.pausedValue : this.doneValue
    this.report(failed > 0 ? "Setlist Lookup Paused" : "Setlist Matched")
  }

  // Once per list, so a reworded line does not report the list again and the
  // first finished pass is the one that measures matching.
  report(name) {
    if (!rememberReportedResponse(`${name}:${window.location.pathname}`)) return

    trackEvent(name, analyticsProperties(this.summaryTarget))
  }

  // Asked lines are remembered because Turbo swaps the answer in a frame later.
  get nextSong() {
    return this.pendingTargets.find((song) => !this.asked.has(song.id))
  }

  async match(url, signal) {
    try {
      while (!signal.aborted) {
        const response = await fetch(url, {
          method: "POST",
          credentials: "same-origin",
          headers: {
            Accept: "text/vnd.turbo-stream.html",
            "X-CSRF-Token": document.querySelector("meta[name='csrf-token']")?.content || ""
          },
          signal
        })
        if (response.status === 202) {
          await pause(BUSY_MS + Math.random() * GAP_MS)
          continue
        }
        if (!response.ok || response.redirected) return false

        Turbo.renderStreamMessage(await response.text())
        return true
      }
    } catch {
      // A dropped connection leaves the line pending for the retry button.
    }
    return false
  }
}

function pause(milliseconds) {
  return new Promise((resolve) => setTimeout(resolve, milliseconds))
}
