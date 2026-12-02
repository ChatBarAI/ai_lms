import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["content", "icon", "toggle"]
  static values = { storageKey: String, cookieName: String }

  connect() {
    const savedState = this.savedState()
    const isExpanded = savedState ?? (this.element.dataset.expanded === "true")
    if (isExpanded) {
      this.expand()
    } else {
      this.collapse()
    }
  }

  savedState() {
    if (!this.hasStorageKeyValue) return null

    try {
      const saved = window.localStorage.getItem(this.storageKeyValue)
      return saved === "true" ? true : saved === "false" ? false : null
    } catch {
      return null
    }
  }

  saveState() {
    const expanded = String(!this.contentTarget.classList.contains("hidden"))
    // A cookie lets the server render the saved state, so the panel does not flash open on load.
    if (this.hasCookieNameValue) {
      document.cookie = `${encodeURIComponent(this.cookieNameValue)}=${expanded}; path=/; max-age=31536000; SameSite=Lax`
      // Turbo snapshots the DOM on leave; keep the server default in step so a cached preview reconnects in the same state.
      this.element.dataset.expanded = expanded
    }
    if (!this.hasStorageKeyValue) return

    try {
      window.localStorage.setItem(this.storageKeyValue, expanded)
    } catch {
      // Materials remain usable when browser storage is unavailable.
    }
  }

  toggle() {
    if (this.contentTarget.classList.contains("hidden")) {
      this.expand()
    } else {
      this.collapse()
    }
    this.saveState()
  }

  complete() {
    this.collapse()
    this.saveState()
  }

  collapse() {
    this.contentTarget.classList.add("hidden")
    if (this.hasIconTarget) {
      this.iconTarget.classList.remove("rotate-90")
    }
    this.setToggleExpanded(false)
    this.dispatch("collapsed")
  }

  expand() {
    this.contentTarget.classList.remove("hidden")
    if (this.hasIconTarget) {
      this.iconTarget.classList.add("rotate-90")
    }
    this.setToggleExpanded(true)
    this.dispatch("expanded")
  }

  // Optional toggle buttons report the state to screen readers; CSS can key off it too.
  setToggleExpanded(expanded) {
    if (!this.hasToggleTarget) return

    this.toggleTargets.forEach(toggle => toggle.setAttribute("aria-expanded", String(expanded)))
  }
}
