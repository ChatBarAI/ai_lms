import { Controller } from "@hotwired/stimulus"

// Reorder lessons by drag (native HTML5 drag-and-drop) or by up/down buttons.
// Each draggable child must have [data-lesson-id]. A descendant with
// [data-sortable-handle] enables drag only when the user grabs that handle.
// Buttons with [data-move-up] / [data-move-down] call moveUp / moveDown.
// If a save fails the page reloads, unless reloadOnError is false (pages with
// other unsaved edits): then the list returns to the last saved order and
// errorMessage is shown below it.
export default class extends Controller {
  static values = { url: String, reloadOnError: { type: Boolean, default: true }, errorMessage: String }

  connect() {
    this.handlers = new WeakMap()
    this.dragged = null
    this.saving = null
    this.dirty = false
    this.savedIds = this.currentIds()
    this.attach()
    this.renumber()
  }

  disconnect() {
    this.items().forEach((item) => this.detachItem(item))
    this.hideError()
  }

  // --- setup ----------------------------------------------------------

  attach() {
    this.items().forEach((item) => this.attachItem(item))
  }

  items() {
    return Array.from(this.element.children).filter((el) => el.dataset.lessonId)
  }

  currentIds() {
    return this.items().map((el) => el.dataset.lessonId)
  }

  attachItem(item) {
    const handle = item.querySelector("[data-sortable-handle]") || item

    const onHandleDown = () => { item.draggable = true }
    const onHandleUp   = () => { item.draggable = false }

    const onDragStart = (e) => {
      this.dragged = item
      item.classList.add("opacity-50")
      e.dataTransfer.effectAllowed = "move"
      try { e.dataTransfer.setData("text/plain", item.dataset.lessonId) } catch (_) { /* Safari */ }
    }
    const onDragEnd = () => {
      item.classList.remove("opacity-50")
      item.draggable = false
      this.dragged = null
      this.renumber()
      this.persist()
    }
    const onDragOver = (e) => {
      if (!this.dragged || this.dragged === item) return
      e.preventDefault()
      e.dataTransfer.dropEffect = "move"
      const rect = item.getBoundingClientRect()
      const before = (e.clientY - rect.top) < (rect.height / 2)
      this.element.insertBefore(this.dragged, before ? item : item.nextSibling)
    }

    handle.addEventListener("mousedown", onHandleDown)
    handle.addEventListener("touchstart", onHandleDown, { passive: true })
    document.addEventListener("mouseup", onHandleUp)
    document.addEventListener("touchend", onHandleUp)
    item.addEventListener("dragstart", onDragStart)
    item.addEventListener("dragend", onDragEnd)
    item.addEventListener("dragover", onDragOver)

    this.handlers.set(item, { handle, onHandleDown, onHandleUp, onDragStart, onDragEnd, onDragOver })
  }

  detachItem(item) {
    const h = this.handlers.get(item)
    if (!h) return
    h.handle.removeEventListener("mousedown", h.onHandleDown)
    h.handle.removeEventListener("touchstart", h.onHandleDown)
    document.removeEventListener("mouseup", h.onHandleUp)
    document.removeEventListener("touchend", h.onHandleUp)
    item.removeEventListener("dragstart", h.onDragStart)
    item.removeEventListener("dragend", h.onDragEnd)
    item.removeEventListener("dragover", h.onDragOver)
    this.handlers.delete(item)
  }

  // --- behaviour ------------------------------------------------------

  moveUp(event) {
    const item = event.currentTarget.closest("[data-lesson-id]")
    const prev = item?.previousElementSibling
    if (!prev) return
    this.element.insertBefore(item, prev)
    this.afterMove(event.currentTarget, item)
  }

  moveDown(event) {
    const item = event.currentTarget.closest("[data-lesson-id]")
    const next = item?.nextElementSibling
    if (!next) return
    this.element.insertBefore(next, item)
    this.afterMove(event.currentTarget, item)
  }

  afterMove(button, item) {
    this.renumber()
    this.persist()
    // Keep keyboard focus on the moved lesson; fall back to the other arrow
    // when this one is now disabled (lesson reached the top or bottom).
    const target = button.disabled ? item.querySelector("[data-move-up]:not(:disabled), [data-move-down]:not(:disabled)") : button
    target?.focus()
  }

  renumber() {
    this.element.querySelectorAll("[data-lesson-number]").forEach((el, idx) => {
      el.textContent = `${idx + 1}`
    })
    const items = this.items()
    items.forEach((item, idx) => {
      const up = item.querySelector("[data-move-up]")
      const down = item.querySelector("[data-move-down]")
      if (up) up.disabled = idx === 0
      if (down) down.disabled = idx === items.length - 1
    })
  }

  // Save the current order. Only one request runs at a time: moves made while
  // it is in flight are sent together once it finishes, so requests can't
  // reach the server out of order and the last order shown is the one stored.
  persist() {
    this.hideError()
    if (this.saving) {
      this.dirty = true
      return this.saving
    }
    this.saving = this.saveLatest().finally(() => { this.saving = null })
    return this.saving
  }

  async saveLatest() {
    do {
      this.dirty = false
      const ids = this.currentIds()
      if (ids.join(",") === this.savedIds.join(",")) continue
      if (!(await this.send(ids))) return this.saveFailed()
      this.savedIds = ids
    } while (this.dirty)
  }

  async send(ids) {
    const token = document.querySelector("meta[name=csrf-token]")?.content
    const response = await fetch(this.urlValue, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "Accept": "application/json",
        "X-CSRF-Token": token || ""
      },
      body: JSON.stringify({ ids })
    }).catch(() => null)
    return Boolean(response?.ok)
  }

  saveFailed() {
    this.dirty = false
    // Reload so the list shows the order actually stored.
    if (this.reloadOnErrorValue) return window.location.reload()

    const byId = new Map(this.items().map((el) => [el.dataset.lessonId, el]))
    this.savedIds.forEach((id) => { if (byId.has(id)) this.element.appendChild(byId.get(id)) })
    this.renumber()
    this.showError()
  }

  showError() {
    this.hideError()
    if (!this.errorMessageValue) return
    this.errorElement = document.createElement("p")
    this.errorElement.setAttribute("role", "alert")
    this.errorElement.className = "mt-2 text-sm text-red-700"
    this.errorElement.textContent = this.errorMessageValue
    this.element.insertAdjacentElement("afterend", this.errorElement)
  }

  hideError() {
    this.errorElement?.remove()
    this.errorElement = null
  }
}
