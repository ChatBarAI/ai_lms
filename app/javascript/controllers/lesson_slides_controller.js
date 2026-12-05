import { Controller } from "@hotwired/stimulus"
import { FIXED_HEIGHT_MEDIA_QUERY } from "controllers/lesson_slides_breakpoint"

// Lesson "slides" layout: shows one step at a time and keeps it inside the screen.
// On wider screens every step gets the same height (the space left below the step's top edge)
// and scrolls inside itself; on phones steps take their natural height.
// The current step is kept in the URL hash so refresh, links and Back return to it. The hash is the
// step's key (#step-quiz), which no element has as its id, so neither the browser nor Turbo scrolls
// the page to it: an element anchor would push the top of the page under the sticky menu.
const FOCUS_STEP_KEY = "lesson-slides-focus-step"

export default class extends Controller {
  static targets = ["viewport", "track", "step", "dot", "controls", "previous", "next", "previousLesson", "nextLesson", "counter", "status"]
  static values = { counter: String, questionCounter: String, quizUnsubmitted: String, saving: String, error: String, minHeight: { type: Number, default: 360 } }

  connect() {
    this.currentIndex = 0
    this.fixedHeightQuery = window.matchMedia(FIXED_HEIGHT_MEDIA_QUERY)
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

    this.fitVideosToTheirRatio()

    const initial = this.stepIndexForHash(window.location.hash)
    const fromElementAnchor = initial !== null && !this.isStepKeyHash(window.location.hash)
    this.show(initial ?? 0, { animate: false, updateHash: fromElementAnchor })
    // Redirects such as #lesson-status or #material-12 point at an element inside a step: show that
    // step and undo the browser's / Turbo's scroll to the element.
    if (fromElementAnchor) this.restoreTopOfPage()

    if (window.sessionStorage.getItem(FOCUS_STEP_KEY) === this.stepTargets[this.currentIndex].dataset.lessonSlidesKey) {
      this.stepTargets[this.currentIndex].focus({ preventScroll: true })
    }
    window.sessionStorage.removeItem(FOCUS_STEP_KEY)
  }

  disconnect() {
    this.fixedHeightQuery.removeEventListener("change", this.onLayoutChange)
    window.removeEventListener("resize", this.onLayoutChange)
    window.removeEventListener("hashchange", this.onHashChange)
    this.resizeObserver?.disconnect()
  }

  // On a one-at-a-time quiz step, Previous / Next move through the questions first.
  previous() {
    if (this.advancing) return
    if (this.activeQuiz()?.retreat()) return this.quizMoved()
    this.goTo(this.currentIndex - 1)
  }

  async next() {
    if (this.advancing) return

    const quiz = this.activeQuiz()
    if (quiz?.advance()) return this.quizMoved()
    // Leaving the quiz with answers not yet submitted, or a video / ChatBar material not yet started
    // (so it cannot be marked complete): say so once, continue on the next press.
    const warning = quiz?.hasUnsubmittedAnswers ? this.quizUnsubmittedValue : this.lockedMaterialHint()
    if (warning && !this.warned && !this.isLast) {
      this.warned = true
      this.showStatus(warning)
      return
    }
    if (this.isLast) return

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

  // The one-at-a-time quiz on the current step, when its questions are on screen.
  activeQuiz() {
    const element = this.stepTargets[this.currentIndex]?.querySelector("[data-controller~='quiz-single']")
    const quiz = element && this.application.getControllerForElementAndIdentifier(element, "quiz-single")
    return quiz?.isActive ? quiz : null
  }

  quizMoved() {
    this.warned = false
    this.clearStatus()
    this.updateControls()
  }

  // quiz-single:changed, also sent when the quiz connects, expands or collapses.
  quizChanged() {
    this.updateControls()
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

  // Undo brings the material's Mark as complete back, so Next marks it again.
  materialUndone(event) {
    const step = event.target.closest("[data-lesson-slides-target~='step']")
    if (step && event.detail?.acknowledgeUrl) step.dataset.lessonSlidesAcknowledgeUrl = event.detail.acknowledgeUrl
  }

  goTo(index) {
    const target = Math.max(0, Math.min(index, this.stepTargets.length - 1))
    if (target === this.currentIndex) return

    // The quiz was locked when the page loaded, so it holds no answers yet: fetch the lesson again to show it.
    // After the visit, focus goes to the quiz step so keyboard users keep their place.
    if (this.quizUnlocked && this.stepTargets[target].querySelector("#lesson-quiz")) {
      const key = this.stepTargets[target].dataset.lessonSlidesKey
      window.sessionStorage.setItem(FOCUS_STEP_KEY, key)
      const url = new URL(window.location.href)
      url.hash = key
      window.Turbo.visit(url.toString(), { action: "replace" })
      return
    }

    this.leave(this.stepTargets[this.currentIndex])
    this.show(target)
  }

  show(index, { animate = true, updateHash = true } = {}) {
    this.currentIndex = index
    this.warned = false
    this.clearStatus()
    this.trackTarget.classList.toggle("transition-none", !animate)
    this.trackTarget.style.transform = `translateX(-${index * 100}%)`

    this.stepTargets.forEach((step, stepIndex) => {
      const active = stepIndex === index
      step.inert = !active
      step.setAttribute("aria-hidden", active ? "false" : "true")
      if (active) step.scrollTop = 0
    })

    if (updateHash) {
      const url = new URL(window.location.href)
      url.hash = this.stepTargets[index].dataset.lessonSlidesKey
      window.history.replaceState(window.history.state, "", url)
    }

    this.updateControls()
    this.layout()
    if (animate) this.bringIntoView()
  }

  // Uploaded videos are not always 16:9: once the size is known, size their box to the real ratio.
  fitVideosToTheirRatio() {
    this.element.querySelectorAll(".slide-fit-media video").forEach((video) => {
      const apply = () => {
        if (!video.videoWidth || !video.videoHeight) return
        video.closest(".slide-fit-media").style.setProperty("--media-ratio", video.videoWidth / video.videoHeight)
      }
      if (video.readyState >= 1) apply()
      else video.addEventListener("loadedmetadata", apply, { once: true })
    })
  }

  leave(step) {
    if (!step) return
    step.querySelectorAll("video, audio").forEach((media) => media.pause())
    step.dispatchEvent(new CustomEvent("lesson-slides:leave"))
  }

  async completeCurrentMaterial() {
    if (!this.stepTargets[this.currentIndex]?.dataset.lessonSlidesAcknowledgeUrl) return false

    const completion = this.currentMaterialCompletion()
    if (!completion) throw new Error("Material completion controller is unavailable")

    return completion.complete()
  }

  // The material on the current step, when it still has to be marked complete.
  currentMaterialCompletion() {
    const step = this.stepTargets[this.currentIndex]
    if (!step?.dataset.lessonSlidesAcknowledgeUrl) return null

    const material = step.querySelector("[data-controller~='material-completion']")
    return material && this.application.getControllerForElementAndIdentifier(material, "material-completion")
  }

  // A video or ChatBar material that has not been started yet cannot be marked complete:
  // its own hint ("Play the video to mark it complete.") says why.
  lockedMaterialHint() {
    const completion = this.currentMaterialCompletion()
    if (!completion?.lockedValue) return null

    return completion.hasHintTarget ? completion.hintTarget.textContent.trim() : null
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

  // A step key (#step-quiz) or the id of an element inside a step (#lesson-status, #material-12).
  stepIndexForHash(hash) {
    const name = this.hashName(hash)
    if (!name) return null

    const keyed = this.stepTargets.findIndex((step) => step.dataset.lessonSlidesKey === name)
    if (keyed >= 0) return keyed

    const step = document.getElementById(name)?.closest("[data-lesson-slides-target~='step']")
    const index = step ? this.stepTargets.indexOf(step) : -1
    return index >= 0 ? index : null
  }

  isStepKeyHash(hash) {
    const name = this.hashName(hash)
    return Boolean(name) && this.stepTargets.some((step) => step.dataset.lessonSlidesKey === name)
  }

  hashName(hash) {
    if (!hash || hash.length < 2) return null
    try {
      return decodeURIComponent(hash.slice(1))
    } catch {
      return null
    }
  }

  // The browser scrolls to an anchor while the page loads and Turbo after it renders, so reset now,
  // on the next frame and once each of those has happened.
  restoreTopOfPage() {
    const toTop = () => window.scrollTo({ top: 0, behavior: "instant" })
    toTop()
    window.requestAnimationFrame(toTop)
    document.addEventListener("turbo:load", toTop, { once: true })
    if (document.readyState !== "complete") window.addEventListener("load", toTop, { once: true })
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
    const quiz = this.activeQuiz()
    const question = quiz?.position
    const moreQuestionsBefore = Boolean(question && question.index > 0)
    const moreQuestionsAfter = Boolean(question && question.index < question.total - 1)
    this.previousTarget.disabled = (this.currentIndex === 0 && !moreQuestionsBefore) || Boolean(this.advancing)
    this.nextTarget.disabled = (this.isLast && !moreQuestionsAfter) || Boolean(this.advancing)

    // At the ends of the deck the button gives way to the previous / next lesson, when there is one.
    const atStart = this.currentIndex === 0 && !moreQuestionsBefore && this.hasPreviousLessonTarget
    const atEnd = this.isLast && !moreQuestionsAfter && this.hasNextLessonTarget
    this.previousTarget.hidden = atStart
    if (this.hasPreviousLessonTarget) this.previousLessonTarget.hidden = !atStart
    this.nextTarget.hidden = atEnd
    if (this.hasNextLessonTarget) this.nextLessonTarget.hidden = !atEnd
    // Keyboard users keep their place when the button they pressed is swapped for the lesson link.
    if (focused === this.previousTarget && atStart) this.previousLessonTarget.focus()
    if (!this.advancing) this.nextTarget.textContent = this.nextTarget.dataset.label
    this.updateProgress(question)
    this.counterTarget.textContent = this.counterValue
      .replace("__CURRENT__", this.currentIndex + 1)
      .replace("__TOTAL__", total)
      .replace("__TITLE__", step?.dataset.lessonSlidesTitle || "") +
      (question ? ` · ${this.questionCounterValue.replace("__CURRENT__", question.index + 1).replace("__TOTAL__", question.total)}` : "")
  }

  // Steps done are full, later ones empty; the current step is full, or on the quiz step
  // filled in proportion to the question on screen.
  updateProgress(question) {
    this.dotTargets.forEach((dot, dotIndex) => {
      let percent = dotIndex < this.currentIndex ? 100 : 0
      if (dotIndex === this.currentIndex) percent = question ? ((question.index + 1) / question.total) * 100 : 100
      const fill = dot.querySelector("[data-bar-fill]")
      if (fill) fill.style.width = `${percent}%`
      if (dotIndex === this.currentIndex) dot.setAttribute("aria-current", "step")
      else dot.removeAttribute("aria-current")
    })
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
