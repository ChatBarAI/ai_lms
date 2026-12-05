import { Controller } from "@hotwired/stimulus"

// Lesson "slides" layout: shows one step at a time and keeps it inside the screen.
// On wider screens every step gets the same height (the space left below the step's top edge)
// and scrolls inside itself; on phones steps take their natural height.
// The current step is kept in the URL hash so refresh, links and Back return to it.
export default class extends Controller {
  static targets = ["viewport", "track", "step", "dot", "controls", "previous", "next", "previousLesson", "nextLesson", "counter", "status"]
  static values = { counter: String, saving: String, error: String, minHeight: { type: Number, default: 360 } }

  connect() {
    this.currentIndex = 0
    this.fixedHeightQuery = window.matchMedia("(min-width: 640px)")
    this.onLayoutChange = () => this.layout()
    this.fixedHeightQuery.addEventListener("change", this.onLayoutChange)
    window.addEventListener("resize", this.onLayoutChange)
    this.onHashChange = () => {
      const index = this.stepIndexForHash(window.location.hash)
      if (index !== null) this.goTo(index)
    }
    window.addEventListener("hashchange", this.onHashChange)
    if (typeof ResizeObserver !== "undefined") {
      this.resizeObserver = new ResizeObserver(() => this.fitToCurrentStep())
    }

    const initial = this.stepIndexForHash(window.location.hash)
    this.show(initial ?? 0, { animate: false, updateHash: false })
  }

  disconnect() {
    this.fixedHeightQuery.removeEventListener("change", this.onLayoutChange)
    window.removeEventListener("resize", this.onLayoutChange)
    window.removeEventListener("hashchange", this.onHashChange)
    this.resizeObserver?.disconnect()
  }

  previous() {
    if (this.advancing) return
    this.goTo(this.currentIndex - 1)
  }

  async next() {
    if (this.advancing || this.isLast) return

    const hadFocus = document.activeElement === this.nextTarget
    this.advancing = true
    this.clearStatus()
    this.nextTarget.disabled = true
    this.nextTarget.textContent = this.savingValue

    try {
      await this.completeCurrentMaterial()
      this.goTo(this.currentIndex + 1)
    } catch (error) {
      this.showStatus(this.errorValue)
    } finally {
      this.advancing = false
      this.updateControls()
      // The button was disabled while saving, which drops focus; keyboard users keep their place.
      if (hadFocus) (this.nextTarget.hidden ? this.nextLessonTarget : this.nextTarget).focus()
    }
  }

  jump({ params: { index } }) {
    if (this.advancing) return
    this.goTo(index)
  }

  keydown(event) {
    if (event.defaultPrevented || event.altKey || event.ctrlKey || event.metaKey) return
    if (this.isEditable(event.target)) return

    if (event.key === "ArrowLeft") {
      event.preventDefault()
      this.previous()
    } else if (event.key === "ArrowRight") {
      event.preventDefault()
      this.next()
    }
  }

  // In-page links such as the quiz's "view required materials" go to the step holding their target.
  followAnchor(event) {
    const link = event.target.closest("a[href^='#']")
    if (!link) return

    const index = this.stepIndexForHash(link.getAttribute("href"))
    if (index === null) return

    event.preventDefault()
    this.goTo(index)
  }

  materialCompleted(event) {
    const step = event.target.closest("[data-lesson-slides-target~='step']")
    step?.removeAttribute("data-lesson-slides-acknowledge-url")
    if (event.detail?.quizUnlocked) this.quizUnlocked = true
  }

  goTo(index) {
    const target = Math.max(0, Math.min(index, this.stepTargets.length - 1))
    if (target === this.currentIndex) return

    // The quiz was locked when the page loaded, so it holds no answers yet: fetch the lesson again to show it.
    // Using the step's id (it has tabindex="-1") lets Turbo leave focus on the step after the visit.
    if (this.quizUnlocked && this.stepTargets[target].querySelector("#lesson-quiz")) {
      const url = new URL(window.location.href)
      url.hash = this.stepTargets[target].id
      window.Turbo.visit(url.toString(), { action: "replace" })
      return
    }

    this.leave(this.stepTargets[this.currentIndex])
    this.show(target)
  }

  show(index, { animate = true, updateHash = true } = {}) {
    this.currentIndex = index
    this.trackTarget.classList.toggle("transition-none", !animate)
    this.trackTarget.style.transform = `translateX(-${index * 100}%)`

    this.stepTargets.forEach((step, stepIndex) => {
      const active = stepIndex === index
      step.inert = !active
      step.setAttribute("aria-hidden", active ? "false" : "true")
      if (active) step.scrollTop = 0
    })
    this.dotTargets.forEach((dot, dotIndex) => {
      const bar = dot.querySelector("[data-bar]")
      bar?.classList.toggle("bg-indigo-600", dotIndex <= index)
      bar?.classList.toggle("bg-gray-200", dotIndex > index)
      if (dotIndex === index) dot.setAttribute("aria-current", "step")
      else dot.removeAttribute("aria-current")
    })

    if (updateHash) {
      const url = new URL(window.location.href)
      url.hash = this.stepTargets[index].id
      window.history.replaceState(window.history.state, "", url)
    }

    this.updateControls()
    this.layout()
    if (animate) this.bringIntoView()
  }

  leave(step) {
    if (!step) return
    step.querySelectorAll("video, audio").forEach((media) => media.pause())
    step.dispatchEvent(new CustomEvent("lesson-slides:leave"))
  }

  async completeCurrentMaterial() {
    const step = this.stepTargets[this.currentIndex]
    if (!step?.dataset.lessonSlidesAcknowledgeUrl) return false

    const material = step.querySelector("[data-controller~='material-completion']")
    const completion = material && this.application.getControllerForElementAndIdentifier(material, "material-completion")
    if (!completion) throw new Error("Material completion controller is unavailable")

    return completion.complete()
  }

  layout() {
    const step = this.stepTargets[this.currentIndex]
    this.resizeObserver?.disconnect()

    if (this.fixedHeightQuery.matches) {
      const height = this.availableHeight()
      this.stepTargets.forEach((s) => { s.style.height = `${height}px` })
      this.viewportTarget.style.height = `${height}px`
    } else {
      this.stepTargets.forEach((s) => { s.style.height = "" })
      if (step) this.resizeObserver?.observe(step)
      this.fitToCurrentStep()
    }
  }

  // Space from the top of the steps (as laid out on the page) to the bottom of the window, less the controls.
  availableHeight() {
    const top = this.viewportTarget.getBoundingClientRect().top + window.scrollY
    const controls = this.controlsTarget.offsetHeight + (this.hasStatusTarget ? this.statusTarget.offsetHeight : 0)
    const bottomGap = 24
    return Math.max(this.minHeightValue, Math.floor(window.innerHeight - top - controls - bottomGap))
  }

  fitToCurrentStep() {
    if (this.fixedHeightQuery.matches) return
    const step = this.stepTargets[this.currentIndex]
    if (step) this.viewportTarget.style.height = `${step.offsetHeight}px`
  }

  // If the reader has scrolled down (e.g. on a phone), bring the top of the steps back into view.
  bringIntoView() {
    const header = document.querySelector(".site-nav")?.getBoundingClientRect().height || 0
    const top = this.element.getBoundingClientRect().top
    if (top >= header) return
    window.scrollTo({ top: Math.max(0, window.scrollY + top - header - 16), behavior: "smooth" })
  }

  stepIndexForHash(hash) {
    if (!hash || hash.length < 2) return null

    let element
    try {
      element = document.getElementById(decodeURIComponent(hash.slice(1)))
    } catch {
      return null
    }
    const step = element?.closest("[data-lesson-slides-target~='step']")
    const index = step ? this.stepTargets.indexOf(step) : -1
    return index >= 0 ? index : null
  }

  isEditable(element) {
    if (!(element instanceof HTMLElement)) return false
    return element.isContentEditable || Boolean(element.closest("input, textarea, select, [contenteditable='true'], trix-editor"))
  }

  get isLast() {
    return this.currentIndex === this.stepTargets.length - 1
  }

  updateControls() {
    const total = this.stepTargets.length
    const step = this.stepTargets[this.currentIndex]
    const focused = document.activeElement
    this.previousTarget.disabled = this.currentIndex === 0 || Boolean(this.advancing)
    this.nextTarget.disabled = this.isLast || Boolean(this.advancing)

    // At the ends of the deck the button gives way to the previous / next lesson, when there is one.
    const atStart = this.currentIndex === 0 && this.hasPreviousLessonTarget
    const atEnd = this.isLast && this.hasNextLessonTarget
    this.previousTarget.hidden = atStart
    if (this.hasPreviousLessonTarget) this.previousLessonTarget.hidden = !atStart
    this.nextTarget.hidden = atEnd
    if (this.hasNextLessonTarget) this.nextLessonTarget.hidden = !atEnd
    // Keyboard users keep their place when the button they pressed is swapped for the lesson link.
    if (focused === this.previousTarget && atStart) this.previousLessonTarget.focus()
    if (!this.advancing) this.nextTarget.textContent = this.nextTarget.dataset.label
    this.counterTarget.textContent = this.counterValue
      .replace("__CURRENT__", this.currentIndex + 1)
      .replace("__TOTAL__", total)
      .replace("__TITLE__", step?.dataset.lessonSlidesTitle || "")
  }

  clearStatus() {
    this.statusTarget.textContent = ""
    this.statusTarget.classList.add("hidden")
  }

  showStatus(message) {
    this.statusTarget.textContent = message
    this.statusTarget.classList.remove("hidden")
  }
}
