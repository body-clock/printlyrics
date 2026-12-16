import { Controller } from "@hotwired/stimulus"
import { updateSongbook } from "lib/songbook_update"

export default class extends Controller {
  static targets = ["toggle", "track", "status"]
  static values = { url: String, error: String, moved: String }

  connect() {
    if (!this.hasToggleTarget) return

    this.element.classList.add("is-ready")
    this.toggleTarget.hidden = false
    this.refreshPositions()
  }

  toggle() {
    const editing = this.element.classList.toggle("is-editing")
    this.toggleTarget.setAttribute("aria-expanded", editing)
    this.statusTarget.textContent = ""
  }

  async move({ currentTarget, params: { offset } }) {
    if (this.saving) return

    const track = currentTarget.closest("[data-preview-binder-song]")
    const tracks = this.trackTargets
    const index = tracks.indexOf(track)
    const neighbor = tracks[index + offset]
    if (!neighbor) return

    const [first, second] = offset === 1 ? [track, neighbor] : [neighbor, track]
    this.saving = true
    this.statusTarget.classList.add("sr-only")
    this.statusTarget.textContent = ""
    this.element.setAttribute("aria-busy", "true")
    try {
      await updateSongbook(this.urlValue, {
        first_token: first.dataset.previewBinderSong,
        second_token: second.dataset.previewBinderSong
      })
    } catch {
      this.statusTarget.classList.remove("sr-only")
      this.statusTarget.textContent = this.errorValue
      return
    } finally {
      this.saving = false
      this.element.removeAttribute("aria-busy")
    }

    // Move the neighbour so the tapped button keeps keyboard focus.
    if (offset === 1) track.before(neighbor)
    else track.after(neighbor)
    const focused = currentTarget === document.activeElement
    this.refreshPositions()
    if (focused && currentTarget.disabled) track.querySelector(".songbook-step:enabled").focus({ preventScroll: true })
    this.dispatch("reordered", { detail: { index, offset } })
    this.statusTarget.textContent = this.movedValue
      .replace("%{position}", index + offset + 1)
      .replace("%{title}", () => track.querySelector(".songbook-track-title").textContent)
    if (this.element.classList.contains("is-editing")) track.scrollIntoView({ block: "nearest" })
  }

  refreshPositions() {
    const tracks = this.trackTargets
    tracks.forEach((track, index) => {
      track.querySelector(".songbook-track-number").textContent = index + 1
      const [up, down] = track.querySelectorAll("[data-songbook-list-offset-param]")
      if (!up) return
      up.disabled = index === 0
      down.disabled = index === tracks.length - 1
    })
  }
}
