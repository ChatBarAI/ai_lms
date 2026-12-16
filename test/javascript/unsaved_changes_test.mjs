import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import test from "node:test"
import vm from "node:vm"

const source = readFileSync(new URL("../../app/javascript/controllers/unsaved_changes_controller.js", import.meta.url), "utf8")

function target() {
  const listeners = new Map()
  return {
    listeners,
    addEventListener: (name, fn) => listeners.set(name, fn),
    removeEventListener: name => listeners.delete(name),
    fire(name, event = {}) { listeners.get(name)?.(event) }
  }
}

function setup({ fields = { authenticity_token: "t1", "lesson[title]": "Intro" }, values = {}, confirmAnswer = true, lockButtons = [] } = {}) {
  const form = Object.assign(target(), { fields: { ...fields } })
  const window = Object.assign(target(), { confirms: [], confirm(message) { this.confirms.push(message); return confirmAnswer } })
  const document = target()
  document.querySelectorAll = selector => selector === "[data-unsaved-changes-lock]" ? lockButtons : []

  class FormData {
    constructor(element) { this.element = element }
    *[Symbol.iterator]() { yield* Object.entries(this.element.fields) }
  }
  const Klass = vm.runInNewContext(source.replace(/^import .*\n/gm, "")
    .replace("export default class", "globalThis.UnsavedChanges = class"), { Controller: class {}, window, document, FormData })
  const controller = Object.assign(new Klass(), {
    element: form, dirtyValue: false, messageValue: "Leave?", lockMessageValue: "Save first", ...values
  })
  controller.connect()
  return { controller, form, window, document }
}

function lockButton() {
  return { disabled: false, removeAttribute(name) { delete this[name] } }
}

function unload(window) {
  const event = { prevented: false, returnValue: undefined, preventDefault() { this.prevented = true } }
  window.fire("beforeunload", event)
  return event
}

function visit(document) {
  const event = { prevented: false, preventDefault() { this.prevented = true } }
  document.fire("turbo:before-visit", event)
  return event
}

test("an untouched form leaves without any prompt", () => {
  const { window, document } = setup()
  assert.equal(unload(window).prevented, false)
  assert.equal(visit(document).prevented, false)
  assert.equal(window.confirms.length, 0)
})

test("an edited form triggers the browser prompt on unload", () => {
  const { form, window } = setup()
  form.fields["lesson[title]"] = "Intro (edited)"
  const event = unload(window)
  assert.equal(event.prevented, true)
  assert.equal(event.returnValue, "")
})

test("Turbo visits ask first and stay put when the author cancels", () => {
  const { form, window, document } = setup({ confirmAnswer: false })
  form.fields["lesson[title]"] = "Changed"
  assert.equal(visit(document).prevented, true)
  assert.deepEqual(window.confirms, ["Leave?"])
})

test("confirming a Turbo visit lets it through without a second prompt", () => {
  const { form, window, document } = setup({ confirmAnswer: true })
  form.fields["lesson[title]"] = "Changed"
  assert.equal(visit(document).prevented, false)
  assert.equal(unload(window).prevented, false)
})

test("undoing an edit clears the warning", () => {
  const { form, window } = setup()
  form.fields["lesson[title]"] = "Changed"
  form.fields["lesson[title]"] = "Intro"
  assert.equal(unload(window).prevented, false)
})

test("editing disables publish and unpublish until the edit is undone", () => {
  const lockButtons = [lockButton(), lockButton()]
  const { form } = setup({ fields: { "course[title]": "Intro" }, lockButtons })

  form.fields["course[title]"] = "Changed"
  form.fire("input")
  for (const button of lockButtons) {
    assert.equal(button.disabled, true)
    assert.equal(button.title, "Save first")
  }

  form.fields["course[title]"] = "Intro"
  form.fire("change")
  for (const button of lockButtons) {
    assert.equal(button.disabled, false)
    assert.equal(button.title, undefined)
  }
})

test("the CSRF token rotating doesn't count as an edit", () => {
  const { form, window } = setup()
  form.fields.authenticity_token = "t2"
  assert.equal(unload(window).prevented, false)
})

test("a chosen file counts as an edit", () => {
  const { form, window } = setup({ fields: { "m[file]": { name: "", size: 0 } } })
  form.fields["m[file]"] = { name: "slides.pdf", size: 1234 }
  assert.equal(unload(window).prevented, true)
})

test("submitting the form never prompts; a failed Turbo submit re-arms the guard", () => {
  const { form, window, document } = setup()
  form.fields["lesson[title]"] = "Changed"
  form.fire("submit")
  assert.equal(unload(window).prevented, false)
  assert.equal(visit(document).prevented, false)
  form.fire("turbo:submit-end", { detail: { success: false } })
  assert.equal(unload(window).prevented, true)
})

test("a page re-rendered after a failed save starts dirty", () => {
  const button = lockButton()
  const { window } = setup({ values: { dirtyValue: true }, lockButtons: [button] })
  assert.equal(unload(window).prevented, true)
  assert.equal(button.disabled, true)
})

test("Trix normalising its value on load is re-baselined, but not after the author typed", () => {
  const { form, window } = setup({ fields: { "m[body]": "<p>Hi</p>" } })
  form.fields["m[body]"] = "<div>Hi</div>"
  form.fire("trix-initialize")
  assert.equal(unload(window).prevented, false)

  form.fire("input")
  form.fields["m[body]"] = "<div>Hi there</div>"
  form.fire("trix-initialize")
  assert.equal(unload(window).prevented, true)
})

test("disconnect removes every listener", () => {
  const { controller, form, window, document } = setup()
  controller.disconnect()
  assert.equal(form.listeners.size, 0)
  assert.equal(window.listeners.size, 0)
  assert.equal(document.listeners.size, 0)
})
