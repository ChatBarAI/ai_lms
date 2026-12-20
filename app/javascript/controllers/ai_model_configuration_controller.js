import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = [
    "provider",
    "model",
    "models",
    "baseUrl",
    "contextWindow",
    "inputCost",
    "outputCost",
    "designOnly",
    "designToggle",
    "markingToggle",
    "confidenceField",
    "markingPrompt"
  ]
  static values = { providers: Object }

  connect() {
    this.previousProvider = this.providerTarget.value
    this.refreshModels()
    this.refreshCapabilities()
  }

  providerChanged() {
    const previous = this.providersValue[this.previousProvider]
    const selected = this.selectedProvider

    if (!selected) return

    if (!this.modelTarget.value || previous?.models.includes(this.modelTarget.value)) {
      this.modelTarget.value = selected.default_model
    }
    if (!this.baseUrlTarget.value || this.baseUrlTarget.value === previous?.base_url) {
      this.baseUrlTarget.value = selected.base_url
    }

    this.applyProviderDefaults(previous, selected)

    this.previousProvider = this.providerTarget.value
    this.refreshModels()
    this.refreshCapabilities({ switched: true })
  }

  applyProviderDefaults(previous, selected) {
    if (this.hasContextWindowTarget && selected.default_context_window_tokens != null) {
      const prevDefault = String(previous?.default_context_window_tokens ?? 128000)
      if (!this.contextWindowTarget.value || this.contextWindowTarget.value === prevDefault) {
        this.contextWindowTarget.value = selected.default_context_window_tokens
      }
    }

    if (this.hasInputCostTarget && selected.default_input_cost_cents_per_million_tokens != null) {
      const prevDefault = Number(previous?.default_input_cost_cents_per_million_tokens ?? 0)
      if (!this.inputCostTarget.value || Number(this.inputCostTarget.value) === prevDefault) {
        this.inputCostTarget.value = selected.default_input_cost_cents_per_million_tokens
      }
    }

    if (this.hasOutputCostTarget && selected.default_output_cost_cents_per_million_tokens != null) {
      const prevDefault = Number(previous?.default_output_cost_cents_per_million_tokens ?? 0)
      if (!this.outputCostTarget.value || Number(this.outputCostTarget.value) === prevDefault) {
        this.outputCostTarget.value = selected.default_output_cost_cents_per_million_tokens
      }
    }
  }

  refreshModels() {
    const models = this.selectedProvider?.models || []
    this.modelsTarget.replaceChildren(...models.map((model) => {
      const option = document.createElement("option")
      option.value = model
      return option
    }))
  }

  refreshCapabilities({ switched = false } = {}) {
    const capabilities = this.selectedProvider?.capabilities || []
    const supportsDesign = capabilities.includes("design")

    this.designOnlyTargets.forEach((element) => {
      element.classList.toggle("hidden", !supportsDesign)
    })

    this.confidenceFieldTargets.forEach((element) => {
      element.classList.toggle("hidden", this.selectedProvider?.kind !== "system_one")
    })

    if (!supportsDesign) {
      if (this.hasDesignToggleTarget) this.designToggleTarget.checked = false
      if (switched && this.hasMarkingToggleTarget) this.markingToggleTarget.checked = true
    }

    if (this.hasMarkingPromptTarget && this.selectedProvider?.default_marking_prompt) {
      this.markingPromptTarget.placeholder = this.selectedProvider.default_marking_prompt
    }
  }

  get selectedProvider() {
    return this.providersValue[this.providerTarget.value]
  }
}
