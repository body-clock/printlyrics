import { Controller } from "@hotwired/stimulus"

// Renders the Turnstile widget for each element that asks for one. The prompt on
// the search-results panel arrives in a Turbo frame update, so the widget is
// rendered per connected element rather than by the API script's own scan of the
// page at load.
//
// The challenge runs in the background, and the one-line miss prompt can be sent
// before it finishes. The server refuses a submission without a token, so an
// early submit is held until the token arrives. If the challenge fails or never
// loads, the form still submits without a token and the server explains the
// refusal. That is the safe direction.
const API_TIMEOUT_MS = 10000
const POLL_INTERVAL_MS = 100

export default class extends Controller {
  static targets = ["status"]
  static values = { siteKey: String, action: String }

  connect() {
    this.settled = false
    this.held = false
    this.form = this.element.closest("form")
    this.boundHold = this.hold.bind(this)
    this.form?.addEventListener("submit", this.boundHold)
    this.beforeCache = () => this.reset()
    document.addEventListener("turbo:before-cache", this.beforeCache)

    this.pollForApi()
  }

  disconnect() {
    clearInterval(this.timer)
    this.stopHoldTimer()
    this.form?.removeEventListener("submit", this.boundHold)
    document.removeEventListener("turbo:before-cache", this.beforeCache)
  }

  pollForApi() {
    if (window.turnstile) return this.renderWidget()

    const startedAt = Date.now()
    this.timer = setInterval(() => this.checkApi(startedAt), POLL_INTERVAL_MS)
  }

  checkApi(startedAt) {
    if (!window.turnstile && Date.now() - startedAt <= API_TIMEOUT_MS) return

    clearInterval(this.timer)
    if (window.turnstile) this.renderWidget()
    else this.settle()
  }

  renderWidget() {
    if (this.widgetId) return

    this.widgetId = window.turnstile.render(this.element.querySelector("[data-turnstile-widget]"), {
      sitekey: this.siteKeyValue,
      action: this.actionValue,
      // The widget's own mode is the site key's, set in the Cloudflare
      // dashboard. This asks it to stay out of the layout until it actually
      // needs the visitor: the challenge still runs and still mints a token, and
      // the server still refuses an unjudged one.
      appearance: "interaction-only",
      ...this.widgetCallbacks()
    })
  }

  widgetCallbacks() {
    return {
      callback: () => this.settle(),
      // The widget retries by itself. Give the retry the same bounded wait.
      "error-callback": () => { if (this.held) this.startHoldTimer() },
      // An expired token is refreshed by the widget, so wait for the new one.
      "expired-callback": () => { this.settled = false },
      // The visitor has to answer now, and that can take any amount of time.
      "before-interactive-callback": () => this.stopHoldTimer()
    }
  }

  hold(event) {
    if (this.settled) return

    event.preventDefault()
    if (this.held) return

    this.held = true
    this.submitter = event.submitter
    this.form.setAttribute("aria-busy", "true")
    this.statusTarget.hidden = false
    this.startHoldTimer()
  }

  startHoldTimer() {
    this.holdTimer ||= setTimeout(() => this.settle(), API_TIMEOUT_MS)
  }

  stopHoldTimer() {
    clearTimeout(this.holdTimer)
    this.holdTimer = null
  }

  // The answer is in, or there will not be one.
  settle() {
    this.settled = true
    if (!this.held) return

    this.release()
    this.form.requestSubmit(this.submitter)
  }

  release() {
    this.stopHoldTimer()
    this.held = false
    this.form.removeAttribute("aria-busy")
    this.statusTarget.hidden = true
  }

  // A cached page must not keep a widget whose token has already been spent, so
  // the widget is removed before Turbo stores the snapshot and rendered again
  // when the page comes back.
  reset() {
    if (this.held) this.release()
    this.settled = false
    if (!this.widgetId) return

    window.turnstile?.remove(this.widgetId)
    this.widgetId = null
  }
}
