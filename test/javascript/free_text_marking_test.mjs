import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import test from "node:test"
import vm from "node:vm"

function controller(name, targets) {
  const source = readFileSync(new URL("../../app/javascript/controllers/" + name + "_controller.js", import.meta.url), "utf8")
  const Klass = vm.runInNewContext(source.replace(/^import .*\n/gm, "")
    .replace("export default class", "globalThis.Editor = class"), {
      Controller: class {}, document: { createElement: () => ({}) }
    })
  return Object.assign(new Klass(), targets)
}

function field() {
  const value = { hidden: false }
  value.classList = { toggle: (name, hidden) => {
    assert.equal(name, "hidden")
    value.hidden = hidden
  } }
  return value
}

test("lesson model selection and expected-answer warning follow the marking mode", () => {
  const fields = [field(), field()]
  const editor = controller("free_text_marking", { modeSelectTarget: { value: "manual" }, aiModelFieldsTargets: fields })
  editor.connect()
  assert.ok(fields.every(element => element.hidden))
  editor.modeSelectTarget.value = "ai_model"
  editor.update()
  assert.ok(fields.every(element => !element.hidden))
  editor.modeSelectTarget.value = "chatbar"
  editor.update()
  assert.ok(fields.every(element => element.hidden))
})

test("selecting Jev shows confidence controls and disables design generation", () => {
  const design = field()
  const confidence = field()
  const editor = controller("ai_model_configuration", {
    providersValue: {
      openai: { kind: "llm", capabilities: ["design", "marking"], models: ["gpt"] },
      typesafe_jev: { kind: "system_one", capabilities: ["marking"], models: ["jev"], default_model: "jev" }
    },
    providerTarget: { value: "openai" }, modelTarget: { value: "gpt" }, baseUrlTarget: { value: "" },
    modelsTarget: { replaceChildren() {} }, designOnlyTargets: [design], confidenceFieldTargets: [confidence],
    hasDesignToggleTarget: true, designToggleTarget: { checked: true },
    hasMarkingToggleTarget: true, markingToggleTarget: { checked: false }
  })
  editor.connect()
  assert.ok(confidence.hidden)
  editor.providerTarget.value = "typesafe_jev"
  editor.providerChanged()
  assert.equal(editor.modelTarget.value, "jev")
  assert.equal(editor.markingToggleTarget.checked, true)
  assert.equal(editor.designToggleTarget.checked, false)
  assert.equal(design.hidden, true)
  assert.equal(confidence.hidden, false)
})
