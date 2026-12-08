import { Controller } from "@hotwired/stimulus"

// For forms Turbo does not handle (data-turbo=false): after the first submit,
// disable the clicked button and show the label, so a slow request can't be sent twice.
export default class extends Controller {
  static values = { label: String }

  submit(event) {
    const button = event.submitter
    if (!button || event.defaultPrevented) return
    this.button = button
    this.original = button.value
    // Wait a tick: a disabled button is left out of the form data.
    setTimeout(() => {
      button.disabled = true
      if (this.labelValue) button.value = this.labelValue
    })
  }

  // Back button can restore the page from cache with the button still disabled.
  reset(event) {
    if (!event.persisted || !this.button) return
    this.button.disabled = false
    this.button.value = this.original
    this.button = null
  }
}
