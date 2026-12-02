import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import test from "node:test"
import vm from "node:vm"

const source = readFileSync(new URL("../../app/javascript/controllers/collapsible_controller.js", import.meta.url), "utf8")

function controller({ storage = new Map(), key = "material-expanded:1:10", expanded = true, document = {} } = {}) {
  const Controller = vm.runInNewContext(source
    .replace(/^import .*\n/gm, "")
    .replace("export default class", "globalThis.Collapsible = class"), {
    Controller: class {},
    document,
    window: { localStorage: {
      getItem: key => storage.get(key) ?? null,
      setItem: (key, value) => storage.set(key, value)
    } }
  })
  const classes = new Set()
  return Object.assign(new Controller(), {
    element: { dataset: { expanded: String(expanded) } },
    hasStorageKeyValue: Boolean(key),
    storageKeyValue: key,
    contentTarget: { classList: {
      add: name => classes.add(name),
      remove: name => classes.delete(name),
      contains: name => classes.has(name)
    } },
    hasIconTarget: false,
    dispatch() {}
  })
}

const isOpen = instance => !instance.contentTarget.classList.contains("hidden")

for (const expanded of [true, false]) {
  test(`uses configured default ${expanded} without saving a user choice`, () => {
    const storage = new Map()
    const instance = controller({ storage, expanded })
    instance.connect()
    assert.equal(isOpen(instance), expanded)
    assert.equal(storage.size, 0)
  })

  test(`restores user choice over default ${expanded} after reconnect and return visit`, () => {
    const storage = new Map()
    const instance = controller({ storage, expanded })
    instance.connect()
    instance.toggle()
    instance.connect()
    assert.equal(isOpen(instance), !expanded)
    const returning = controller({ storage, expanded })
    returning.connect()
    assert.equal(isOpen(returning), !expanded)
    returning.toggle()
    assert.equal(isOpen(returning), expanded)
    assert.equal(storage.get(returning.storageKeyValue), String(expanded))
  })
}

test("keeps choices separate for different users, guests and materials", () => {
  const storage = new Map()
  const first = controller({ storage })
  first.connect()
  first.toggle()
  for (const key of ["material-expanded:2:10", "material-expanded:guest:10", "material-expanded:1:11"]) {
    const other = controller({ storage, key })
    other.connect()
    assert.equal(isOpen(other), true)
  }
})

test("other collapsibles do not read or write browser state", () => {
  const storage = new Map([["", "true"]])
  const instance = controller({ storage, key: "", expanded: false })
  instance.connect()
  assert.equal(isOpen(instance), false)
  instance.toggle()
  instance.toggle()
  assert.equal(storage.get(""), "true")
})

test("invalid saved values fall back to the material default", () => {
  const storage = new Map([["material-expanded:1:10", "invalid"]])
  const instance = controller({ storage })
  instance.connect()
  assert.equal(isOpen(instance), true)
})

test("blocked storage does not prevent opening or closing materials", () => {
  const storage = {
    get() { throw new Error("Storage blocked") },
    set() { throw new Error("Storage blocked") }
  }
  const instance = controller({ storage })
  instance.connect()
  assert.equal(isOpen(instance), true)
  instance.toggle()
  assert.equal(isOpen(instance), false)
  instance.toggle()
  assert.equal(isOpen(instance), true)
})

test("toggle buttons report the open state through aria-expanded", () => {
  const attributes = new Map()
  const toggle = { setAttribute: (name, value) => attributes.set(name, value) }
  const instance = Object.assign(controller({ key: "" }), {
    hasToggleTarget: true,
    toggleTargets: [toggle]
  })
  instance.connect()
  assert.equal(attributes.get("aria-expanded"), "true")
  instance.toggle()
  assert.equal(attributes.get("aria-expanded"), "false")
  instance.toggle()
  assert.equal(attributes.get("aria-expanded"), "true")
})

test("a cookie name saves the choice for the server and skips browser storage", () => {
  const storage = new Map()
  const document = { cookie: "" }
  const instance = Object.assign(controller({ storage, key: "", expanded: true, document }), {
    hasCookieNameValue: true,
    cookieNameValue: "subjects_guide_expanded_7"
  })
  instance.connect()
  assert.equal(document.cookie, "", "connecting alone must not write a cookie")
  instance.toggle()
  assert.equal(document.cookie, "subjects_guide_expanded_7=false; path=/; max-age=31536000; SameSite=Lax")
  instance.toggle()
  assert.match(document.cookie, /^subjects_guide_expanded_7=true;/)
  assert.equal(storage.size, 0)
})

test("collapsibles without a cookie name never write cookies", () => {
  const document = { cookie: "" }
  const instance = controller({ document })
  instance.connect()
  instance.toggle()
  assert.equal(document.cookie, "")
})

test("a cookie-backed toggle keeps data-expanded in sync so Turbo snapshots restore the visible state", () => {
  const document = { cookie: "" }
  const instance = Object.assign(controller({ key: "", expanded: true, document }), {
    hasCookieNameValue: true,
    cookieNameValue: "subjects_guide_expanded_guest"
  })
  instance.connect()
  instance.toggle()
  assert.equal(instance.element.dataset.expanded, "false")

  // A Turbo preview reconnects the controller on the cached DOM: it must stay closed.
  instance.connect()
  assert.equal(isOpen(instance), false)
})
