import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["modeSelect", "aiModelFields"]

  connect() {
    this.update()
  }

  update() {
    const isAiModel = this.modeSelectTarget.value === "ai_model"
    this.aiModelFieldsTargets.forEach((element) => {
      element.classList.toggle("hidden", !isAiModel)
    })
  }
}
