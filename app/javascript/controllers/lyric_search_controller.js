import { Controller } from "@hotwired/stimulus"

const MINIMUM_SELECTION_FEEDBACK_MS = 400

export default class extends Controller {
  static targets = [
    "query",
    "panel",
    "manual",
    "idleLabel",
    "busyLabel",
    "resultButton",
    "resultIdle",
    "resultBusy"
  ]

  connect() {
    // Without this controller both paths remain available in normal flow.
    this.manualTarget.inert = this.hasPanelTarget && !this.panelTarget.hidden
    this.frame = this.element.closest("turbo-frame")
    this.boundPrepareRender = this.prepareRender.bind(this)
    this.boundShowOutcome = this.showOutcome.bind(this)
    this.frame.addEventListener("turbo:before-frame-render", this.boundPrepareRender)
    this.frame.addEventListener("turbo:frame-load", this.boundShowOutcome)
  }

  disconnect() {
    this.manualTarget.inert = false
    this.frame.removeEventListener("turbo:before-frame-render", this.boundPrepareRender)
    this.frame.removeEventListener("turbo:frame-load", this.boundShowOutcome)
  }

  start(event) {
    event.currentTarget.setAttribute("aria-busy", "true")
    this.idleLabelTarget.hidden = true
    this.busyLabelTarget.hidden = false
  }

  finish(event) {
    event.currentTarget.setAttribute("aria-busy", "false")
    this.idleLabelTarget.hidden = false
    this.busyLabelTarget.hidden = true
  }

  selecting(event) {
    const form = event.currentTarget
    const button = form.querySelector('[data-lyric-search-target~="resultButton"]')

    this.selectionStartedAt = performance.now()
    form.setAttribute("aria-busy", "true")
    for (const result of this.resultButtonTargets) result.disabled = true
    button.classList.add("is-loading")
    this.toggleResultState(form, true)
  }

  selected(event) {
    if (event.detail.success) return

    this.resetResultState(event.currentTarget)
  }

  prepareRender(event) {
    const next = event.detail.newFrame
    if (next.querySelector("#song-search-results")) this.keepDraft(next)
    if (!this.selectionStartedAt) return

    const elapsed = performance.now() - this.selectionStartedAt
    const remaining = MINIMUM_SELECTION_FEEDBACK_MS - elapsed
    if (remaining > 0) this.deferRender(event, remaining)
    else this.selectionStartedAt = null
  }

  // Searching replaces the Turbo frame. Carry typed words into the new
  // manual form locally, without including them in the search request.
  keepDraft(next) {
    const fields = this.manualTarget.querySelectorAll('input[type="text"], textarea')
    if (![...fields].some(field => field.value !== field.defaultValue)) return

    for (const field of fields) {
      next.querySelector(`#${field.id}`).value = field.value
    }
  }

  deferRender(event, remaining) {
    event.preventDefault()
    setTimeout(() => {
      this.selectionStartedAt = null
      event.detail.resume()
    }, remaining)
  }

  // The frame replaces its content without moving the page. Loaded lyrics land
  // below a phone's first screen, and a reopened list lands above the form.
  // Restoring a cached page never loads the frame, so Back keeps its place.
  showOutcome(event) {
    if (event.target !== this.frame) return

    const review = document.getElementById("lyric_review")
    if (review) this.reveal(review)
    else if (this.hasPanelTarget) {
      if (this.queryTarget.getBoundingClientRect().bottom < 0) this.reveal(this.element, this.panelTarget)
      else this.panelTarget.focus({ preventScroll: true })
    }
  }

  reveal(container, target = container) {
    container.scrollIntoView({ block: "start" })
    target.focus({ preventScroll: true })
  }

  close(event) {
    if (!this.hasPanelTarget || this.panelTarget.hidden) return
    if (event.target !== document.body && !this.element.contains(event.target)) return

    event.preventDefault()
    this.hideResults()
    this.queryTarget.focus()
  }

  // Keep the query that the miss filled in as the title. Following the
  // fragment through Turbo can reload the empty entry frame on a restored page.
  continueManually(event) {
    const field = document.getElementById(event.currentTarget.hash.slice(1))
    if (!field) return

    event.preventDefault()
    this.hideResults()
    field.focus({ preventScroll: true })
    field.scrollIntoView({ block: "nearest" })
  }

  hideResults() {
    if (!this.hasPanelTarget) return

    this.panelTarget.hidden = true
    this.manualTarget.inert = false
  }

  toggleResultState(form, loading) {
    form.querySelectorAll('[data-lyric-search-target~="resultIdle"]').forEach((element) => {
      element.hidden = loading
    })
    const busy = form.querySelector('[data-lyric-search-target~="resultBusy"]')
    if (busy) busy.hidden = !loading
  }

  resetResultState(form) {
    form.setAttribute("aria-busy", "false")
    this.resultButtonTargets.forEach((button) => {
      button.disabled = false
      button.classList.remove("is-loading")
    })
    this.toggleResultState(form, false)
  }
}
