import { Controller } from "@hotwired/stimulus"

// Design revision form: shows details for the selected AI model and adds
// suggested phrases to the design request.
export default class extends Controller {
  static targets = ["model", "modelInfo", "request"]

  connect() {
    this.modelChanged()
  }

  modelChanged() {
    if (!this.hasModelTarget || !this.hasModelInfoTarget) return

    const option = this.modelTarget.selectedOptions[0]
    const parts = [option?.dataset.description, option?.dataset.pricing].filter(Boolean)
    this.modelInfoTarget.textContent = parts.join(" · ")
    this.modelInfoTarget.classList.toggle("hidden", parts.length === 0)
  }

  suggest({ params: { text } }) {
    if (!this.hasRequestTarget || !text) return

    const field = this.requestTarget
    const current = field.value.trimEnd()
    if (!current.includes(text)) {
      field.value = current ? `${current}\n${text}` : text
      field.dispatchEvent(new Event("input", { bubbles: true }))
    }
    field.focus()
    field.setSelectionRange(field.value.length, field.value.length)
  }
}
