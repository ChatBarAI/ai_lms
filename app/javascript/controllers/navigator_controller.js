import { Controller } from "@hotwired/stimulus"

// The Navigator page: four stacked layers (subject, course, lesson,
// inside the lesson). Picking an item in one layer shows its children in the
// layer below and picks the remembered or first child, all the way down.
// The server renders the starting selection, so the navigator works without JS.
// The URL keeps the selection (?course=<slug>&lesson=<id>, left out at the viewer's
// own place), so it can be shared and comes back when the student presses Back.
const LEVELS = ["subject", "course", "lesson", "inside"]

export default class extends Controller {
  static targets = ["item", "group", "caption", "preview", "crumb", "crumbItem", "strip", "openLesson", "home"]
  // Ids of the viewer's own place, top level first, from the server (the page may start elsewhere via the URL).
  static values = { home: Array }

  connect() {
    this.homeIds = this.homeValue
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
    // Some browsers do not focus a button on click; focus it so the arrow keys carry on from here.
    this.pick(this.itemFor(event.currentTarget), { preventScroll: true })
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
    this.updateUrl()
  }

  // Bound on window. Left and right move along a level, even before any card has focus
  // (the level last used, lessons by default). Up and down jump between levels once a
  // card has focus; until then they scroll the page as usual. Typing in a field is left alone.
  keydown(event) {
    if (event.defaultPrevented || event.altKey || event.ctrlKey || event.metaKey || event.shiftKey) return
    if (!["ArrowLeft", "ArrowRight", "ArrowUp", "ArrowDown", "Home", "End"].includes(event.key)) return

    const focused = document.activeElement
    const focusedItem = focused && this.element.contains(focused) ? this.itemFor(focused) : null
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
      this.focusItem(next)
      return
    }

    const siblings = this.visibleItems(level)
    const position = siblings.indexOf(current)
    const target = { ArrowRight: siblings[position + 1], ArrowLeft: siblings[position - 1], Home: siblings[0], End: siblings.at(-1) }[event.key]
    if (!target) return

    event.preventDefault()
    this.pick(target)
  }

  scroll(event) {
    const strip = this.stripFor(event.currentTarget)
    const direction = Number(event.currentTarget.dataset.direction)
    strip.scrollBy({ left: direction * strip.clientWidth * 0.8, behavior: "smooth" })
  }

  updateScrollButtons() {
    this.stripTargets.forEach(strip => {
      const group = this.groupFor(strip)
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

  // Select an item the viewer chose (click or arrow key), keep focus on it and refresh "Back to where I am".
  pick(item, focusOptions = {}) {
    this.choose(item)
    this.focusItem(item, focusOptions)
    this.updateHomeButton()
    this.updateUrl()
  }

  // Focus a card's button and remember its level for the arrow keys.
  focusItem(item, focusOptions = {}) {
    this.activeLevel = item.dataset.level
    this.button(item).focus(focusOptions)
  }

  choose(item, { cascade = true } = {}) {
    const level = item.dataset.level
    this.visibleItems(level).forEach(candidate => this.button(candidate).setAttribute("aria-pressed", String(candidate === item)))
    this.revealInStrip(item)
    this.setCrumb(level, item)
    this.setPreview(level, item.dataset.image)

    const childLevel = LEVELS[LEVELS.indexOf(level) + 1]
    if (!childLevel) return

    this.showGroup(childLevel, item.dataset.id)
    requestAnimationFrame(() => this.updateScrollButtons())
    if (!cascade) return

    const children = this.visibleItems(childLevel)
    const child = children.find(candidate => this.isPressed(candidate)) || children[0]
    if (child) this.choose(child)
    else this.clearFrom(childLevel)
  }

  // Nothing to pick at this level (an empty course): empty the layers below and the crumbs that pointed into them.
  clearFrom(level) {
    LEVELS.slice(LEVELS.indexOf(level)).forEach(deeper => {
      this.ofLevel(this.crumbItemTargets, deeper).forEach(item => { item.hidden = true })
      this.setPreview(deeper, null)
      if (deeper !== level) this.showGroup(deeper, "none")
    })
    if (this.hasOpenLessonTarget && LEVELS.indexOf(level) <= LEVELS.indexOf("lesson")) this.openLessonTarget.hidden = true
  }

  // Show the level's group for this parent, hide the rest, and put its caption in the label column.
  showGroup(level, parentId) {
    let shown
    this.ofLevel(this.groupTargets, level).forEach(group => {
      const match = group.dataset.parent === parentId
      group.hidden = !match
      if (match) shown = group
    })
    const caption = this.ofLevel(this.captionTargets, level)[0]
    if (caption) caption.textContent = shown?.dataset.caption || ""
  }

  // The selected item's cover in the layer's label column, or the "no image" placeholder.
  setPreview(level, url) {
    const preview = this.ofLevel(this.previewTargets, level)[0]
    if (!preview) return

    const image = preview.querySelector("[data-preview-image]")
    preview.querySelector("[data-preview-empty]").hidden = Boolean(url)
    if (!url) {
      image.hidden = true
      return
    }
    if (image.getAttribute("src") === url && !image.hidden) return

    // Fade the new cover in: jump to transparent with no transition, then let the img's
    // transition-opacity animate back to full once the image has loaded (or straight away if cached).
    image.style.transition = "none"
    image.style.opacity = "0"
    image.hidden = false
    void image.offsetWidth
    image.style.transition = ""
    const reveal = () => requestAnimationFrame(() => { image.style.opacity = "" })
    image.onload = reveal
    image.onerror = reveal
    image.src = url
    if (image.complete) reveal()
  }

  setCrumb(level, item) {
    const crumb = this.ofLevel(this.crumbTargets, level)[0]
    if (crumb) {
      crumb.textContent = item.dataset.name
      crumb.title = item.dataset.name
      crumb.href = item.dataset.url
    }
    this.ofLevel(this.crumbItemTargets, level).forEach(wrapper => { wrapper.hidden = false })
    if (level === "lesson" && this.hasOpenLessonTarget) {
      this.openLessonTarget.href = item.dataset.url
      this.openLessonTarget.hidden = false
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
    if (this.hasHomeTarget) this.homeTarget.hidden = !this.isAwayFromHome()
  }

  // Put the selection in the URL without adding a history entry (each arrow key would
  // otherwise be one), keeping Turbo's history state so Back and Forward still work.
  updateUrl() {
    const url = new URL(window.location.href)
    url.searchParams.delete("course")
    url.searchParams.delete("lesson")
    if (this.isAwayFromHome()) {
      const course = this.pressedIn("course")
      const lesson = this.pressedIn("lesson")
      if (course) url.searchParams.set("course", course.dataset.param)
      if (course && lesson) url.searchParams.set("lesson", lesson.dataset.id)
    }
    if (url.href !== window.location.href) window.history.replaceState(window.history.state, "", url)
  }

  isAwayFromHome() {
    const current = this.pressedItems().map(item => item.dataset.id)
    return this.homeIds.length !== current.length || this.homeIds.some((id, index) => current[index] !== id)
  }

  pressedIn(level) {
    return this.visibleItems(level).find(item => this.isPressed(item))
  }

  deepestLevel() {
    return this.pressedItems().at(-1)?.dataset.level || LEVELS[0]
  }

  pressedItems() {
    return LEVELS.map(level => this.pressedIn(level)).filter(Boolean)
  }

  visibleItems(level) {
    return this.ofLevel(this.itemTargets, level).filter(item => this.isShown(item))
  }

  // The targets (items, groups, captions, crumbs…) that belong to one level.
  ofLevel(targets, level) {
    return targets.filter(target => target.dataset.level === level)
  }

  isShown(item) {
    return !this.groupFor(item)?.hidden
  }

  isPressed(item) {
    return this.button(item).getAttribute("aria-pressed") === "true"
  }

  itemFor(element) {
    return element.closest("[data-navigator-target~='item']")
  }

  groupFor(element) {
    return element.closest("[data-navigator-target~='group']")
  }

  stripFor(element) {
    return this.groupFor(element)?.querySelector("[data-navigator-target~='strip']")
  }

  button(item) {
    return item.querySelector("button[aria-pressed]")
  }
}
