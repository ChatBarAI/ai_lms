import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import test from "node:test"
import vm from "node:vm"

const controllerSource = readFileSync(new URL("../../app/javascript/controllers/lesson_sidebar_controller.js", import.meta.url), "utf8")
const scrollLockSource = readFileSync(new URL("../../app/javascript/controllers/scroll_lock.js", import.meta.url), "utf8")

function body() {
  const classes = new Set()
  return {
    classList: {
      toggle(name, enabled) { enabled ? classes.add(name) : classes.delete(name) },
      remove(name) { classes.delete(name) },
      contains(name) { return classes.has(name) }
    }
  }
}

for (const desktop of [true, false]) {
  for (const newConnectsFirst of [true, false]) {
    test(`${desktop ? "desktop column" : "mobile drawer"}: outgoing cleanup ${newConnectsFirst ? "after" : "before"} incoming presentation`, () => {
      const oldBody = body()
      const newBody = body()
      const document = { body: oldBody, removeEventListener() {} }
      const context = vm.createContext({
        document,
        window: { matchMedia: () => ({ matches: desktop }), removeEventListener() {} },
        Controller: class {}
      })
      vm.runInContext(scrollLockSource.replaceAll("export function", "function"), context)
      const Sidebar = vm.runInContext(controllerSource
        .replace(/^import .*\n/gm, "")
        .replace("export default class", "globalThis.Sidebar = class"), context)
      const instance = element => Object.assign(new Sidebar(), {
        element,
        hasOverlayTarget: true,
        overlayTarget: { getAttribute: () => "false", setAttribute() {} }
      })
      const outgoing = instance(oldBody)
      const incoming = instance(newBody)
      outgoing.applyPresentation()
      document.body = newBody
      if (newConnectsFirst) incoming.applyPresentation()
      outgoing.disconnect()
      if (!newConnectsFirst) incoming.applyPresentation()

      assert.equal(newBody.classList.contains("lesson-sidebar-inline-active"), desktop)
      assert.equal(newBody.classList.contains("overflow-hidden"), !desktop)
      assert.equal(oldBody.classList.contains("lesson-sidebar-inline-active"), false)
      incoming.unlockPage()
      assert.equal(newBody.classList.contains("lesson-sidebar-inline-active"), false)
      assert.equal(newBody.classList.contains("overflow-hidden"), false)
    })
  }
}

function progressElement(key, label) {
  const element = {
    dataset: { lessonSidebarProgress: key },
    label,
    replaceWith(next) { element.replacedBy = next }
  }
  return element
}

function sidebarForProgress(incomingElements) {
  const parsedFrom = []
  const context = vm.createContext({
    document: { importNode: (node) => ({ ...node, imported: true }) },
    DOMParser: class {
      parseFromString(html) {
        parsedFrom.push(html)
        return { getElementById: (id) => (id === "lesson-course-sidebar" ? { querySelectorAll: () => incomingElements } : null) }
      }
    },
    Controller: class {}
  })
  const Sidebar = vm.runInContext(controllerSource
    .replace(/^import .*\n/gm, "")
    .replace("export default class", "globalThis.Sidebar = class"), context)
  const course = progressElement("course", "old course")
  const lesson = progressElement("lesson-7", "old lesson")
  const sidebar = Object.assign(new Sidebar(), {
    hasOverlayTarget: true,
    overlayTarget: { id: "lesson-course-sidebar" },
    panelTarget: { querySelectorAll: () => [course, lesson] }
  })
  return { sidebar, course, lesson, parsedFrom }
}

const frameRender = (id, html = "<html></html>") => ({
  target: { id },
  detail: { fetchResponse: { responseHTML: Promise.resolve(html) } }
})

test("a lesson status frame refresh updates the sidebar's course and lesson progress in place", async () => {
  const { sidebar, course, lesson } = sidebarForProgress([
    progressElement("course", "new course"),
    progressElement("lesson-7", "new lesson")
  ])

  await sidebar.refreshProgress(frameRender("lesson-status-frame"))

  assert.equal(course.replacedBy.label, "new course")
  assert.equal(course.replacedBy.imported, true)
  assert.equal(lesson.replacedBy.label, "new lesson")
})

test("other frame renders leave the sidebar alone", async () => {
  const { sidebar, course, parsedFrom } = sidebarForProgress([progressElement("course", "new course")])

  await sidebar.refreshProgress(frameRender("some-other-frame"))

  assert.equal(course.replacedBy, undefined)
  assert.deepEqual(parsedFrom, [])
})

function fakeElement(attributes = {}) {
  const classes = new Set()
  return {
    dataset: {},
    isConnected: true,
    focused: 0,
    focus() { this.focused += 1 },
    contains: () => false,
    getAttribute: name => attributes[name] ?? null,
    setAttribute(name, value) { attributes[name] = value },
    classList: {
      add: (...names) => names.forEach(name => classes.add(name)),
      remove: (...names) => names.forEach(name => classes.delete(name)),
      toggle(name, enabled) { enabled ? classes.add(name) : classes.delete(name) },
      contains: name => classes.has(name)
    }
  }
}

function eventTarget() {
  const listeners = []
  return {
    listeners,
    addEventListener(type, handler) {
      // Browsers ignore a missing handler and a repeated registration.
      if (handler && !listeners.some(l => l.type === type && l.handler === handler)) listeners.push({ type, handler })
    },
    removeEventListener(type, handler) {
      const index = listeners.findIndex(l => l.type === type && l.handler === handler)
      if (index >= 0) listeners.splice(index, 1)
    },
    dispatch(type, event) { listeners.filter(l => l.type === type).forEach(l => l.handler(event)) }
  }
}

function lifecyclePage({ desktop, saved = null }) {
  const storage = new Map(saved === null ? [] : [["lesson-progress-sidebar-open", saved]])
  const document = { ...eventTarget(), body: fakeElement() }
  document.activeElement = document.body
  const window = { ...eventTarget(), matchMedia: () => ({ matches: desktop }), setTimeout: () => 1, clearTimeout() {} }
  const context = vm.createContext({
    document,
    window,
    sessionStorage: { getItem: key => storage.get(key) ?? null, setItem: (key, value) => storage.set(key, value) },
    // Like Stimulus, reading a target that is not in the page throws.
    Controller: class { get overlayTarget() { throw new Error('Missing target element "overlay"') } }
  })
  vm.runInContext(scrollLockSource.replaceAll("export function", "function"), context)
  const Sidebar = vm.runInContext(controllerSource
    .replace(/^import .*\n/gm, "")
    .replace("export default class", "globalThis.Sidebar = class"), context)
  const overlay = fakeElement({ "aria-hidden": "true" })
  const drawer = {
    backdropTarget: fakeElement(),
    panelTarget: fakeElement(),
    closeButtonTarget: fakeElement(),
    scrollAreaTarget: { scrollTop: 0 }
  }

  const build = element => {
    const sidebar = Object.assign(new Sidebar(), { element, openButtonTarget: fakeElement(), hasOverlayTarget: false, hasPanelTarget: false })
    sidebar.initialize()
    return sidebar
  }
  const attachOverlay = sidebar => {
    Object.defineProperty(sidebar, "overlayTarget", { value: overlay, configurable: true })
    Object.assign(sidebar, drawer, { hasOverlayTarget: true, hasPanelTarget: true })
    sidebar.overlayTargetConnected()
  }
  return { document, window, overlay, drawer, build, attachOverlay }
}

const keydown = key => ({ key, preventDefault() {} })

for (const desktop of [true, false]) {
  const layout = desktop ? "desktop column" : "mobile drawer"

  test(`${layout}: a full load restores an open drawer that Escape can close`, () => {
    const { document, overlay, build, attachOverlay } = lifecyclePage({ desktop, saved: "true" })
    const sidebar = build(document.body)
    attachOverlay(sidebar)
    sidebar.connect()

    assert.equal(overlay.getAttribute("aria-hidden"), "false")
    assert.equal(document.body.classList.contains("overflow-hidden"), !desktop)

    document.dispatch("keydown", keydown("Escape"))
    assert.equal(overlay.getAttribute("aria-hidden"), "true")
    assert.equal(document.body.classList.contains("overflow-hidden"), false)
    assert.equal(sidebar.openButtonTarget.focused, 1)
  })

  test(`${layout}: a Turbo visit restores the drawer once Turbo puts it back`, () => {
    const { document, window, overlay, drawer, build, attachOverlay } = lifecyclePage({ desktop, saved: "true" })
    const outgoing = build(document.body)
    attachOverlay(outgoing)
    outgoing.connect()

    document.body = fakeElement()
    document.activeElement = document.body
    overlay.dataset.scrollTop = "240"
    const incoming = build(document.body)
    assert.doesNotThrow(() => incoming.connect())
    assert.doesNotThrow(() => document.dispatch("turbo:before-cache", {}))
    outgoing.disconnect()
    attachOverlay(incoming)

    assert.equal(overlay.getAttribute("aria-hidden"), "false")
    assert.equal(incoming.openButtonTarget.getAttribute("aria-expanded"), "true")
    assert.equal(drawer.scrollAreaTarget.scrollTop, 240)
    assert.equal(overlay.dataset.scrollTop, undefined)
    assert.equal(document.body.classList.contains("lesson-sidebar-inline-active"), desktop)
    assert.equal(document.body.classList.contains("overflow-hidden"), !desktop)
    assert.equal(document.listeners.filter(l => l.type === "keydown").length, 1)

    document.dispatch("keydown", keydown("Escape"))
    assert.equal(overlay.getAttribute("aria-hidden"), "true")
    assert.equal(document.body.classList.contains("overflow-hidden"), false)

    incoming.disconnect()
    assert.equal(document.listeners.length, 0)
    assert.equal(window.listeners.length, 0)
  })
}

test("a Turbo visit keeps a closed drawer closed", () => {
  const { document, overlay, build, attachOverlay } = lifecyclePage({ desktop: true, saved: "false" })
  const sidebar = build(document.body)
  sidebar.connect()
  attachOverlay(sidebar)

  assert.equal(overlay.getAttribute("aria-hidden"), "true")
  assert.equal(overlay.classList.contains("invisible"), true)
  assert.equal(document.listeners.some(l => l.type === "keydown"), false)
})
