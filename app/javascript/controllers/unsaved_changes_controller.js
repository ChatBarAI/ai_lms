import { Controller } from "@hotwired/stimulus"

const IGNORED_FIELDS = new Set(["authenticity_token", "_method"])

// Warns before an author leaves a form with edits that were not saved.
//
// Attach to a <form>. "Dirty" means the form's submittable values differ from
// what they were when the page loaded, so undoing an edit clears the warning
// and unnamed helper fields (e.g. an "Insert HTML" scratch box) never count.
// Set data-unsaved-changes-dirty-value="true" when the page re-renders a failed
// save: the fields then hold the author's unsaved values from the start.
//
// Covers every way out: full page loads and links in non-Turbo areas
// (beforeunload, the browser's own prompt) and Turbo visits such as the
// "Back to lesson" header link (turbo:before-visit, a confirm dialog).
//
// Buttons anywhere on the page marked data-unsaved-changes-lock (e.g. Publish)
// are disabled while the form is dirty, so they can't act on a stale saved copy.
export default class extends Controller {
  static values = {
    dirty: Boolean,
    message: { type: String, default: "You have unsaved changes. Leave this page and lose them?" },
    lockMessage: { type: String, default: "Save your changes first." }
  }

  connect() {
    this.submitting = false
    this.interacted = false
    this.baseline = this.snapshot()

    this.onEdit = () => { this.interacted = true; this.syncLocks() }
    this.onTrixInitialize = () => { if (!this.interacted) this.baseline = this.snapshot(); this.syncLocks() }
    this.onSubmit = () => { this.submitting = true }
    this.onSubmitEnd = event => { if (!event.detail?.success) this.submitting = false }
    this.onBeforeUnload = event => {
      if (!this.isDirty()) return
      event.preventDefault()
      event.returnValue = ""
    }
    this.onBeforeVisit = event => {
      if (!this.isDirty()) return
      if (window.confirm(this.messageValue)) {
        this.submitting = true // leaving on purpose: don't ask again on unload
      } else {
        event.preventDefault()
      }
    }
    this.onPageShow = event => { if (event.persisted) this.submitting = false }

    this.element.addEventListener("input", this.onEdit)
    this.element.addEventListener("change", this.onEdit)
    // Trix may normalise its hidden input after load; re-baseline unless the author already typed.
    this.element.addEventListener("trix-initialize", this.onTrixInitialize)
    this.element.addEventListener("submit", this.onSubmit)
    this.element.addEventListener("turbo:submit-end", this.onSubmitEnd)
    window.addEventListener("beforeunload", this.onBeforeUnload)
    window.addEventListener("pageshow", this.onPageShow)
    document.addEventListener("turbo:before-visit", this.onBeforeVisit)
    this.syncLocks()
  }

  disconnect() {
    this.element.removeEventListener("input", this.onEdit)
    this.element.removeEventListener("change", this.onEdit)
    this.element.removeEventListener("trix-initialize", this.onTrixInitialize)
    this.element.removeEventListener("submit", this.onSubmit)
    this.element.removeEventListener("turbo:submit-end", this.onSubmitEnd)
    window.removeEventListener("beforeunload", this.onBeforeUnload)
    window.removeEventListener("pageshow", this.onPageShow)
    document.removeEventListener("turbo:before-visit", this.onBeforeVisit)
  }

  syncLocks() {
    const dirty = this.isDirty()
    for (const button of document.querySelectorAll("[data-unsaved-changes-lock]")) {
      button.disabled = dirty
      if (dirty) button.title = this.lockMessageValue
      else button.removeAttribute("title")
    }
  }

  isDirty() {
    if (this.submitting) return false
    return this.dirtyValue || this.snapshot() !== this.baseline
  }

  snapshot() {
    const parts = []
    for (const [name, value] of new FormData(this.element)) {
      if (IGNORED_FIELDS.has(name)) continue
      const text = typeof value === "string" ? value : `file:${value.name}:${value.size}`
      parts.push(`${name}=${text}`)
    }
    return JSON.stringify(parts)
  }
}
