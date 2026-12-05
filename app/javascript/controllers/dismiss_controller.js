import { Controller } from "@hotwired/stimulus"

// Removes its element, e.g. a flash message the reader has finished with.
export default class extends Controller {
  dismiss() {
    this.element.remove()
  }
}
