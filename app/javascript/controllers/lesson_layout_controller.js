import { Controller } from "@hotwired/stimulus"

// Lesson form: options that only apply to the page layout are hidden while Slides is chosen
// (in slides every material is already its own step). Hidden fields still submit their value.
export default class extends Controller {
  static targets = ["select", "pageOnly"]

  connect() {
    this.update()
  }

  update() {
    const slides = this.selectTarget.value === "slides"
    this.pageOnlyTargets.forEach((field) => field.classList.toggle("hidden", slides))
  }
}
