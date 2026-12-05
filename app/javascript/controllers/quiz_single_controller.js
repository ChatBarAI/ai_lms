import { Controller } from "@hotwired/stimulus"

// Drives the one-at-a-time quiz layout.
// Shows one question slide at a time; prev/next arrows navigate between them.
// Auto-advances to the next unanswered slide on radio selection.
// Enables submit once every question has been answered.
// In the lesson slides layout the deck's Next / Previous drive the questions through
// advance() / retreat(); "quiz-single:changed" tells the deck when the question changes.
export default class extends Controller {
  static targets = ["slide", "track", "viewport", "submit", "submitContainer", "prevBtn", "nextBtn", "currentIndex", "counter", "hint"]
  static values = { hideProgressWhileCollapsed: Boolean }

  connect() {
    this.current = 0
    this.answered = new Set()
    this._observeSlideSizes()
    this._observePanelVisibility()
    this._disableSubmit()
    this._update()
    requestAnimationFrame(() => this._syncViewportHeight())

    if (this.hideProgressWhileCollapsedValue) this.onCollapsed()
  }

  disconnect() {
    if (this._resizeObserver) this._resizeObserver.disconnect()
    if (this._resizeHandler) window.removeEventListener("resize", this._resizeHandler)
    if (this._panelObserver) this._panelObserver.disconnect()
  }

  onExpanded() {
    this._announce()
    if (!this.hideProgressWhileCollapsedValue || !this.hasCounterTarget) return
    this.counterTarget.classList.remove("hidden")
  }

  onCollapsed() {
    this._announce()
    if (!this.hideProgressWhileCollapsedValue || !this.hasCounterTarget) return
    this.counterTarget.classList.add("hidden")
  }

  // ── Used by the lesson slides deck ──────────────────────────────────────

  // The questions are on screen: not collapsed and not behind a "start quiz" gate.
  get isActive() {
    return this.hasViewportTarget && this.viewportTarget.getClientRects().length > 0
  }

  get position() {
    return { index: this.current, total: this.slideTargets.length }
  }

  // Answers given on this page that would be lost by leaving without submitting.
  get hasUnsubmittedAnswers() {
    if (this.answered.size > 0) return true
    return this.slideTargets.some((slide) => this._freeTextInput(slide)?.value.trim())
  }

  // Deck Next. Records a typed answer the way the question's own button does, otherwise
  // moves to the next question. Returns false on the last question, so the deck moves on.
  advance() {
    const slide = this.slideTargets[this.current]
    const input = this._freeTextInput(slide)
    if (input?.value.trim() && !this.answered.has(slide.dataset.questionId)) {
      this._recordTextAnswer(slide)
      return true
    }
    if (this.current >= this.slideTargets.length - 1) return false
    this.next()
    return true
  }

  // Deck Previous. Returns false on the first question, so the deck goes back a step.
  retreat() {
    if (this.current === 0) return false
    this.prev()
    return true
  }

  prev() {
    if (this.current > 0) {
      this.current--
      this._update()
      this._focusCurrentTextInput()
    }
  }

  next() {
    if (this.current < this.slideTargets.length - 1) {
      this.current++
      this._update()
      this._focusCurrentTextInput()
    }
  }

  radioChanged(event) {
    const slide = event.target.closest("[data-quiz-single-target='slide']")
    if (!slide) return
    this.answered.add(slide.dataset.questionId)
    this._markDone(slide)

    const next = this._nextUnanswered(this.current + 1)
    if (next !== -1) {
      this.current = next
      this._update()
      this._focusCurrentTextInput()
    } else if (this.answered.size >= this.slideTargets.length) {
      this._enableSubmit()
    }
  }

  tabAdvance(event) {
    if (event.key !== "Tab" || event.shiftKey) return
    event.preventDefault()
    event.currentTarget.click()
  }

  textNext(event) {
    event.preventDefault()
    const slide = event.currentTarget.closest("[data-quiz-single-target='slide']")
    if (!slide) return
    const input = this._freeTextInput(slide)
    if (!input || !input.value.trim()) { input && input.focus(); return }
    this._recordTextAnswer(slide)
  }

  _recordTextAnswer(slide) {
    this.answered.add(slide.dataset.questionId)
    this._markDone(slide)
    const next = this._nextUnanswered(this.current + 1)
    if (next !== -1) {
      this.current = next
      this._update()
      const nextInput = this._freeTextInput(this.slideTargets[next])
      if (nextInput) nextInput.focus({ preventScroll: true })
    } else if (this.answered.size >= this.slideTargets.length) {
      this._enableSubmit()
    }
  }

  _nextUnanswered(from) {
    for (let i = from; i < this.slideTargets.length; i++) {
      if (!this.answered.has(this.slideTargets[i].dataset.questionId)) return i
    }
    for (let i = 0; i < from; i++) {
      if (!this.answered.has(this.slideTargets[i].dataset.questionId)) return i
    }
    return -1
  }

  _update() {
    const total = this.slideTargets.length
    if (this.hasTrackTarget) {
      this.trackTarget.style.transform = `translateX(-${this.current * 100}%)`
    }
    this._syncViewportHeight()

    if (this.hasCurrentIndexTarget) {
      this.currentIndexTarget.textContent = this.current + 1
    }
    if (this.hasPrevBtnTarget) this.prevBtnTarget.disabled = this.current === 0
    if (this.hasNextBtnTarget) {
      const isLast = this.current === total - 1
      this.nextBtnTarget.disabled = isLast
      this.nextBtnTarget.textContent = isLast ? "Done ✓" : "→"
    }
    this._announce()
  }

  _announce() {
    this.dispatch("changed", { detail: this.position })
  }

  _syncViewportHeight(retry = true) {
    if (!this.hasViewportTarget) return
    const activeSlide = this.slideTargets[this.current]
    if (!activeSlide) return
    const height = activeSlide.offsetHeight
    if (height === 0) {
      if (retry) requestAnimationFrame(() => this._syncViewportHeight(false))
      return
    }
    this.viewportTarget.style.height = `${height}px`
  }

  // The viewport has an explicit pixel height, so it must follow the active
  // slide whenever that slide's size changes — not only on window resize.
  // E.g. the AI tutor side panel narrows the column without resizing the
  // window, answer choices wrap, and the slide grows taller.
  _observeSlideSizes() {
    if (typeof ResizeObserver === "undefined") {
      this._resizeHandler = () => this._syncViewportHeight()
      window.addEventListener("resize", this._resizeHandler)
      return
    }
    this._resizeObserver = new ResizeObserver(() => this._syncViewportHeight())
    this.slideTargets.forEach((slide) => this._resizeObserver.observe(slide))
  }

  _observePanelVisibility() {
    const panel = this.element.closest("[data-quiz-content-panel]")
    if (!panel || typeof MutationObserver === "undefined") return

    this._panelObserver = new MutationObserver(() => {
      this._syncViewportHeight()
    })
    this._panelObserver.observe(panel, {
      attributes: true,
      attributeFilter: ["class", "style", "hidden"]
    })
  }

  _focusCurrentTextInput() {
    const input = this._freeTextInput(this.slideTargets[this.current])
    if (input) input.focus({ preventScroll: true })
  }

  _freeTextInput(container) {
    return container?.querySelector("textarea[data-free-text-answer='true'], textarea[name^='answers['], input[type='text']")
  }

  _markDone(slide) {
    const checkmark = slide.querySelector("[data-checkmark]")
    if (checkmark) checkmark.classList.remove("hidden")
    slide.querySelector(".border.border-gray-200.rounded-lg")
      ?.classList.add("border-indigo-300")
  }

  _disableSubmit() {
    if (this.hasSubmitContainerTarget) this.submitContainerTarget.classList.add("hidden")
    if (!this.hasSubmitTarget) return
    this.submitTarget.disabled = true
  }

  _enableSubmit() {
    if (this.hasSubmitContainerTarget) {
      this.submitContainerTarget.classList.remove("hidden")
      this.submitContainerTarget.scrollIntoView({ behavior: "smooth", block: "center" })
    }
    if (!this.hasSubmitTarget) return
    this.submitTarget.disabled = false
  }
}
