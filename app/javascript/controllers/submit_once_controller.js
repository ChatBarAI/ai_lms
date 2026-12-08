import { Controller } from "@hotwired/stimulus"

// For forms Turbo does not handle (data-turbo=false; Turbo forms use data-turbo-submits-with):
// after the first submit, cancel any repeat submit and show the label on the clicked button,
// so a slow request can't be sent twice.
// The submitting flag is the guard, not the button's disabled state: other controllers
// (quiz, quiz-single) re-enable the button when an answer changes.
// Disabling the button leaves its own name/value (commit) out of the form data; nothing reads it.
export default class extends Controller {
  static values = { label: String }

  submit(event) {
    if (this.submitting) {
      event.preventDefault()
      return
    }
    if (event.defaultPrevented) return

    this.submitting = true
    const button = event.submitter
    if (!button) return
    this.button = button
    this.original = button.value
    button.disabled = true
    if (this.labelValue) button.value = this.labelValue
  }

  // Back button can restore the page from cache mid-submit: allow submitting again.
  reset(event) {
    if (!event.persisted || !this.submitting) return
    this.submitting = false
    if (!this.button) return
    this.button.disabled = false
    this.button.value = this.original
    this.button = null
  }
}
