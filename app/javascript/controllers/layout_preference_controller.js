import { Controller } from "@hotwired/stimulus"
import { SettingsStore } from "lib/settings_store"

const SIZE_KEY = "printlyrics-size"
const SIZES = ["s", "m", "l", "xl"]

// Starting a book carries the visible layout into its entries. Combining
// from the entry form has no sheet in view, so use the reader's size and Auto.
export default class extends Controller {
  connect() {
    this.settings = new SettingsStore()
    this.sync = this.sync.bind(this)
    this.element.addEventListener("submit", this.sync)
    this.sync()
  }

  disconnect() {
    this.element.removeEventListener("submit", this.sync)
  }

  // Recheck on submit so the book follows this preview even if storage is blocked.
  sync() {
    const size = this.selected("size") || this.settings.get(SIZE_KEY, "m")
    this.setInput("size", SIZES.includes(size) ? size : "m")
    this.setInput("columns", this.selected("columns") || "auto")
  }

  selected(kind) {
    const bar = this.element.closest(".control-bar")
    const option = bar?.querySelector(`[data-preview-layout="${kind}"] [aria-pressed="true"]`)
    return option?.dataset.previewValue
  }

  setInput(name, value) {
    const input = this.element.querySelector(`input[name="${name}"]`)
    if (input) input.value = value
  }
}
