import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["form", "button", "status", "hint", "undo", "done"]
  static values = { error: String, reloadOnQuizUnlock: Boolean, locked: Boolean }

  async submit(event) {
    event.preventDefault()
    try {
      await this.complete()
    } catch (error) {
      this.statusTarget.textContent = this.errorValue
    }
  }

  complete() {
    if (this.completionRequest) return this.completionRequest
    if (this.isDone || this.lockedValue) return Promise.resolve(false)

    this.completionRequest = this.saveCompletion().finally(() => {
      this.completionRequest = null
    })
    return this.completionRequest
  }

  // Marked complete: the form is hidden and the done label shows instead.
  get isDone() {
    return !this.hasFormTarget || this.formTarget.hidden
  }

  // Video and ChatBar materials unlock once the learner starts them.
  unlock() {
    if (!this.lockedValue) return
    this.lockedValue = false
    if (this.hasButtonTarget) this.buttonTarget.disabled = false
    if (this.hasHintTarget) this.hintTarget.remove()
  }

  // Clicking into an embedded YouTube or Vimeo player focuses its iframe, which blurs the window.
  frameFocused() {
    setTimeout(() => {
      const active = document.activeElement
      if (active?.tagName === "IFRAME" && this.element.contains(active)) this.unlock()
    }, 0)
  }

  async saveCompletion() {
    const form = this.formTarget
    const button = this.buttonTarget
    button.disabled = true
    this.statusTarget.textContent = ""

    try {
      const response = await fetch(form.action, {
        method: "POST",
        headers: {
          Accept: "application/json",
          "X-CSRF-Token": document.querySelector("meta[name='csrf-token']")?.content
        },
        credentials: "same-origin"
      })
      if (!response.ok) throw new Error(`Material acknowledgement failed (${response.status})`)
      const result = await response.json()
      if (result.acknowledged !== true) throw new Error("Material acknowledgement was not confirmed")

      this.showDone(form)
      if (result.lesson_completed === true) {
        // A completed lesson can no longer be undone, so drop the other materials' undo buttons too.
        document.querySelectorAll("[data-material-completion-target='undo']").forEach((undo) => undo.remove())
      } else if (this.hasUndoTarget) {
        this.undoTarget.hidden = false
      }
      this.dispatch("completed", { detail: { quizUnlocked: result.quiz_unlocked === true } })
      if (this.reloadOnQuizUnlockValue && result.quiz_unlocked === true) {
        this.showUnlockedQuiz()
      } else if (result.progress_changed === true) {
        this.refreshLessonStatus()
      }
      return true
    } finally {
      button.disabled = false
    }
  }

  // Swap the form for the done label, at the form's height so the row does not jump.
  showDone(form) {
    if (this.hasDoneTarget) {
      this.doneTarget.style.minHeight = `${form.getBoundingClientRect().height}px`
      this.doneTarget.hidden = false
    }
    form.hidden = true
  }

  // Undo in place: the material is marked not complete and its Mark as complete button comes back.
  // Undoing a required material can lock the quiz again; only then is the lesson fetched again.
  async undo(event) {
    event.preventDefault()
    if (this.undoRequest) return

    const undo = this.undoTarget
    const button = undo.querySelector("button")
    if (button) button.disabled = true
    this.statusTarget.textContent = ""

    try {
      this.undoRequest = fetch(undo.action, {
        method: "DELETE",
        headers: {
          Accept: "application/json",
          "X-CSRF-Token": document.querySelector("meta[name='csrf-token']")?.content
        },
        credentials: "same-origin"
      })
      const response = await this.undoRequest
      const result = await response.json().catch(() => ({}))
      if (result.lesson_completed === true) {
        // The lesson was completed meanwhile, so no material can be undone any more.
        document.querySelectorAll("[data-material-completion-target='undo']").forEach((form) => form.remove())
        this.statusTarget.textContent = result.error || this.errorValue
        return
      }
      if (!response.ok || result.acknowledged !== false) throw new Error(`Material undo failed (${response.status})`)

      if (this.hasDoneTarget) this.doneTarget.hidden = true
      if (this.hasFormTarget) this.formTarget.hidden = false
      undo.hidden = true
      this.dispatch("undone", { detail: { acknowledgeUrl: this.hasFormTarget ? this.formTarget.action : null } })
      if (result.quiz_locked === true) {
        this.showLockedQuiz()
      } else if (result.progress_changed === true) {
        this.refreshLessonStatus()
      }
    } catch (error) {
      this.statusTarget.textContent = this.errorValue
    } finally {
      this.undoRequest = null
      if (button) button.disabled = false
    }
  }

  // Fetch the lesson again, staying where the reader is: the slides step in the hash, or this material.
  showLockedQuiz() {
    const url = new URL(window.location.href)
    if (!url.hash) url.hash = this.element.id
    window.Turbo.visit(url.toString(), { action: "replace" })
  }

  // The quiz was locked until now, so no answers can be lost by fetching the whole lesson again.
  // "replace" makes Turbo fetch the page instead of only scrolling to the anchor on the same URL.
  showUnlockedQuiz() {
    const url = new URL(window.location.href)
    url.hash = document.getElementById("lesson-quiz") ? "lesson-quiz" : "lesson-status"
    window.Turbo.visit(url.toString(), { action: "replace" })
  }

  // Reload only the progress card so a quiz in progress keeps its answers.
  refreshLessonStatus() {
    const frame = document.getElementById("lesson-status-frame")
    if (!frame) return

    const url = new URL(window.location.href)
    url.hash = ""
    if (frame.getAttribute("src") === url.toString()) {
      frame.reload()
    } else {
      frame.setAttribute("src", url.toString())
    }
  }
}
