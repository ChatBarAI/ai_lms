import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import test from "node:test"
import vm from "node:vm"

const source = readFileSync(new URL("../../app/javascript/controllers/pwa_install_controller.js", import.meta.url), "utf8")

function setup() {
  const props = new Map()
  const observers = []
  const document = {
    cookie: "",
    documentElement: { style: { setProperty: (k, v) => props.set(k, v), removeProperty: k => props.delete(k) } }
  }
  const window = { addEventListener() {}, removeEventListener() {}, matchMedia: () => ({ matches: false }), navigator: { userAgent: "Chrome", platform: "Linux" }, location: { protocol: "https:" } }
  class ResizeObserver {
    constructor(fn) { this.fn = fn; this.active = true; observers.push(this) }
    observe() {}
    disconnect() { this.active = false }
  }
  const Klass = vm.runInNewContext(source.replace(/^import .*\n/gm, "")
    .replace("export default class", "globalThis.Pwa = class"), { Controller: class {}, document, window, ResizeObserver })
  const classes = new Set(["hidden"])
  const container = { offsetHeight: 120, classList: { add: c => classes.add(c), remove: c => classes.delete(c) } }
  const controller = Object.assign(new Klass(), { hasContainerTarget: true, containerTarget: container, hasDetailsTarget: false, hasTitleTarget: false, hasPrimaryButtonTarget: false })
  controller.connect()
  return { controller, container, props, observers }
}

test("the banner publishes its height while shown so sticky save bars sit above it", () => {
  const { controller, container, props, observers } = setup()
  assert.equal(props.has("--bottom-overlay-height"), false)
  controller.handleBeforeInstallPrompt({ preventDefault() {} })
  assert.equal(props.get("--bottom-overlay-height"), "120px")

  container.offsetHeight = 180 // e.g. iOS steps expanded
  observers[0].fn()
  assert.equal(props.get("--bottom-overlay-height"), "180px")
})

test("dismissing or disconnecting the banner clears the height", () => {
  const { controller, props, observers } = setup()
  controller.handleBeforeInstallPrompt({ preventDefault() {} })
  controller.dismiss()
  assert.equal(props.has("--bottom-overlay-height"), false)
  assert.equal(observers[0].active, false)

  const second = setup()
  second.controller.handleBeforeInstallPrompt({ preventDefault() {} })
  second.controller.disconnect()
  assert.equal(second.props.has("--bottom-overlay-height"), false)
})
