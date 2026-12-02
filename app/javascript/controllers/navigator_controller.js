import { Controller } from "@hotwired/stimulus"

// The Navigator page: four stacked layers (subject, course, lesson,
// inside the lesson). Picking an item in one layer shows its children in the
// layer below and picks the remembered or first child, all the way down.
// The server renders the starting selection, so the navigator works without JS.
const LEVELS = ["subject", "course", "lesson", "inside"]

export default class extends Controller {
  static targets = ["item", "group", "caption", "crumb", "crumbItem", "strip", "openLesson", "home"]

  connect() {
    this.homeIds = this.pressedItems().map(item => item.dataset.id)
    this.resizeObserver = new ResizeObserver(() => this.updateScrollButtons())
    this.stripTargets.forEach(strip => this.resizeObserver.observe(strip))
    this.pressedItems().forEach(item => this.revealInStrip(item, "instant"))
    this.updateScrollButtons()
    this.updateHomeButton()
  }

  disconnect() {
    this.resizeObserver?.disconnect()
  }

  select(event) {
    const item = event.currentTarget.closest("[data-navigator-target~='item']")
    this.choose(item)
    this.activeLevel = item.dataset.level
    // Some browsers do not focus a button on click; focus it so the arrow keys carry on from here.
    this.button(item).focus({ preventScroll: true })
    this.updateHomeButton()
  }

  // Back to the viewer's own place (the selection the page loaded with).
  goHome() {
    this.homeIds.forEach(id => {
      const item = this.itemTargets.find(candidate => candidate.dataset.id === id && this.isShown(candidate))
      if (item) this.choose(item, { cascade: false })
    })
    const deepest = this.pressedItems().at(-1)
    if (deepest) this.choose(deepest)
    this.updateHomeButton()
  }

  // Bound on window. Left and right move along a level, even before any card has focus
  // (the level last used, lessons by default). Up and down jump between levels once a
  // card has focus; until then they scroll the page as usual. Typing in a field is left alone.
  keydown(event) {
    if (event.defaultPrevented || event.altKey || event.ctrlKey || event.metaKey || event.shiftKey) return
    if (!["ArrowLeft", "ArrowRight", "ArrowUp", "ArrowDown", "Home", "End"].includes(event.key)) return

    const focused = document.activeElement
    const focusedItem = focused && this.element.contains(focused) ? focused.closest("[data-navigator-target~='item']") : null
    const pageHasFocus = !focused || focused === document.body
    if (!focusedItem && !pageHasFocus) return
    if (!focusedItem && event.key !== "ArrowLeft" && event.key !== "ArrowRight") return

    const level = focusedItem?.dataset.level || this.activeLevel || this.deepestLevel()
    const current = focusedItem || this.pressedIn(level)
    if (!current) return

    if (event.key === "ArrowDown" || event.key === "ArrowUp") {
      const step = event.key === "ArrowDown" ? 1 : -1
      let index = LEVELS.indexOf(level) + step
      let next
      while (index >= 0 && index < LEVELS.length && !(next = this.pressedIn(LEVELS[index]))) index += step
      if (!next) return

      event.preventDefault()
      this.activeLevel = next.dataset.level
      this.button(next).focus()
      return
    }

    const siblings = this.visibleItems(level)
    const position = siblings.indexOf(current)
    const target = { ArrowRight: siblings[position + 1], ArrowLeft: siblings[position - 1], Home: siblings[0], End: siblings.at(-1) }[event.key]
    if (!target) return

    event.preventDefault()
    this.choose(target)
    this.activeLevel = level
    this.button(target).focus()
    this.updateHomeButton()
  }

  scroll(event) {
    const strip = this.stripFor(event.currentTarget)
    const direction = Number(event.currentTarget.dataset.direction)
    strip.scrollBy({ left: direction * strip.clientWidth * 0.8, behavior: "smooth" })
  }

  updateScrollButtons() {
    this.stripTargets.forEach(strip => {
      const group = strip.closest("[data-navigator-target~='group']")
      const overflow = strip.scrollWidth > strip.clientWidth + 2
      group.querySelectorAll("[data-direction]").forEach(button => {
        button.classList.toggle("invisible", !overflow)
        const atStart = strip.scrollLeft <= 2
        const atEnd = strip.scrollLeft + strip.clientWidth >= strip.scrollWidth - 2
        button.disabled = Number(button.dataset.direction) < 0 ? atStart : atEnd
      })
    })
  }

  // private

  choose(item, { cascade = true } = {}) {
    const level = item.dataset.level
    this.visibleItems(level).forEach(candidate => this.button(candidate).setAttribute("aria-pressed", String(candidate === item)))
    this.revealInStrip(item)
    this.setCrumb(level, item)

    const childLevel = LEVELS[LEVELS.indexOf(level) + 1]
    if (!childLevel) return

    this.showGroup(childLevel, item.dataset.id)
    requestAnimationFrame(() => this.updateScrollButtons())
    if (!cascade) return

    const children = this.visibleItems(childLevel)
    const child = children.find(candidate => this.button(candidate).getAttribute("aria-pressed") === "true") || children[0]
    if (child) this.choose(child)
    else this.clearFrom(childLevel)
  }

  // Nothing to pick at this level (an empty course): empty the layers below and the crumbs that pointed into them.
  clearFrom(level) {
    LEVELS.slice(LEVELS.indexOf(level)).forEach(deeper => {
      this.crumbItemTargets.filter(item => item.dataset.level === deeper).forEach(item => item.classList.add("hidden"))
      if (deeper === level) return

      this.showGroup(deeper, "none")
    })
    if (this.hasOpenLessonTarget && LEVELS.indexOf(level) <= LEVELS.indexOf("lesson")) this.openLessonTarget.classList.add("hidden")
  }

  // Show the level's group for this parent, hide the rest, and put its caption in the label column.
  showGroup(level, parentId) {
    let shown
    this.groupTargets
      .filter(group => group.dataset.level === level)
      .forEach(group => {
        const match = group.dataset.parent === parentId
        group.classList.toggle("hidden", !match)
        if (match) shown = group
      })
    const caption = this.captionTargets.find(candidate => candidate.dataset.level === level)
    if (caption) caption.textContent = shown?.dataset.caption || ""
  }

  setCrumb(level, item) {
    const crumb = this.crumbTargets.find(candidate => candidate.dataset.level === level)
    if (crumb) {
      crumb.textContent = item.dataset.name
      crumb.title = item.dataset.name
      crumb.href = item.dataset.url
    }
    this.crumbItemTargets.filter(wrapper => wrapper.dataset.level === level).forEach(wrapper => wrapper.classList.remove("hidden"))
    if (level === "lesson" && this.hasOpenLessonTarget) {
      this.openLessonTarget.querySelector("a").href = item.dataset.url
      this.openLessonTarget.classList.remove("hidden")
    }
  }

  revealInStrip(item, behavior = "smooth") {
    const strip = this.stripFor(item)
    if (!strip) return

    const left = item.getBoundingClientRect().left - strip.getBoundingClientRect().left + strip.scrollLeft
    const right = left + item.offsetWidth
    if (left < strip.scrollLeft) strip.scrollTo({ left: left - 8, behavior })
    else if (right > strip.scrollLeft + strip.clientWidth) strip.scrollTo({ left: right - strip.clientWidth + 8, behavior })
  }

  updateHomeButton() {
    if (!this.hasHomeTarget) return

    const current = this.pressedItems().map(item => item.dataset.id)
    const away = this.homeIds.some((id, index) => current[index] !== id)
    this.homeTarget.classList.toggle("hidden", !away)
  }

  pressedIn(level) {
    return this.visibleItems(level).find(item => this.button(item).getAttribute("aria-pressed") === "true")
  }

  deepestLevel() {
    return this.pressedItems().at(-1)?.dataset.level || LEVELS[0]
  }

  pressedItems() {
    return LEVELS.map(level => this.visibleItems(level).find(item => this.button(item).getAttribute("aria-pressed") === "true")).filter(Boolean)
  }

  visibleItems(level) {
    return this.itemTargets.filter(item => item.dataset.level === level && this.isShown(item))
  }

  isShown(item) {
    return !item.closest("[data-navigator-target~='group']")?.classList.contains("hidden")
  }

  stripFor(element) {
    return element.closest("[data-navigator-target~='group']")?.querySelector("[data-navigator-target~='strip']")
  }

  button(item) {
    return item.querySelector("button[aria-pressed]")
  }
}
