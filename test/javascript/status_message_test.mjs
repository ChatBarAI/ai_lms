import assert from "node:assert/strict"
import test from "node:test"
import vm from "node:vm"
import { MESSAGE_TONE_CLASSES, showMessage } from "../../app/javascript/controllers/status_message.js"
import { loadController, loadShared } from "./support/avatar_tutor_loader.mjs"

function fakeElement() {
  const classes = new Set(["hidden", "rounded", "border"])
  return {
    classes,
    textContent: "",
    classList: { toggle(name, on) { on ? classes.add(name) : classes.delete(name) } }
  }
}

test("each tone applies only its own colours and an empty message hides the box", () => {
  const element = fakeElement()
  for (const [tone, classes] of Object.entries(MESSAGE_TONE_CLASSES)) {
    showMessage(element, `A ${tone} message`, tone)
    assert.equal(element.textContent, `A ${tone} message`)
    assert.ok(!element.classes.has("hidden"))
    classes.forEach((klass) => assert.ok(element.classes.has(klass), `${tone} adds ${klass}`))
    Object.entries(MESSAGE_TONE_CLASSES)
      .filter(([other]) => other !== tone)
      .flatMap(([, others]) => others)
      .forEach((klass) => assert.ok(!element.classes.has(klass), `${tone} removes ${klass}`))
  }
  showMessage(element, "")
  assert.ok(element.classes.has("hidden"))
  assert.ok(element.classes.has("rounded") && element.classes.has("border"))
})

test("ChatBar microphone problems show in the red error box", () => {
  const context = vm.createContext({ Controller: class {}, window: {}, document: {} })
  loadShared("status_message.js", context)
  const Tutor = loadController("cbai_embed_controller.js", context)
  const micStatus = fakeElement()
  const tutor = Object.assign(new Tutor(), { hasMicStatusTarget: true, micStatusTarget: micStatus })
  tutor.setMicStatus("Could not access the microphone. Please try again.")
  assert.ok(micStatus.classes.has("bg-red-50") && micStatus.classes.has("text-red-800"))
  assert.ok(!micStatus.classes.has("hidden"))
  tutor.setMicStatus("")
  assert.ok(micStatus.classes.has("hidden"))
})
