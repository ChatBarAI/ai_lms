// Runs without Rails: node --test test/javascript/lesson_slides_locked_material_test.mjs
import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import test from "node:test"
import vm from "node:vm"

const source = readFileSync(new URL("../../app/javascript/controllers/lesson_slides_controller.js", import.meta.url), "utf8")

// A deck on a material step whose material-completion controller is locked (video / ChatBar not started) or not.
function deck({ locked }) {
  const LessonSlides = vm.runInNewContext(source
    .replace(/^import .*\n/gm, "")
    .replace("export default class", "globalThis.LessonSlides = class"), {
    Controller: class {},
    FIXED_HEIGHT_MEDIA_QUERY: "(min-width: 640px)",
    document: { activeElement: null },
    window: {}
  })

  const completion = {
    lockedValue: locked,
    hasHintTarget: locked,
    hintTarget: { textContent: "  Play the video to mark it complete.  " },
    calls: 0,
    complete() {
      this.calls += 1
      return Promise.resolve(!this.lockedValue)
    }
  }
  const material = {}
  const step = (acknowledgeUrl) => ({
    dataset: { lessonSlidesAcknowledgeUrl: acknowledgeUrl },
    querySelector: (selector) => (selector.includes("material-completion") ? material : null)
  })

  const controller = Object.assign(new LessonSlides(), {
    currentIndex: 0,
    stepTargets: [ step("/materials/1/acknowledge"), step(undefined), step(undefined) ],
    nextTarget: { disabled: false, hidden: false, textContent: "Next", dataset: { label: "Next" } },
    savingValue: "Saving…",
    errorValue: "Please try again.",
    quizUnsubmittedValue: "You have answers that are not submitted.",
    application: { getControllerForElementAndIdentifier: (element, identifier) => (element === material && identifier === "material-completion" ? completion : null) },
    status: null,
    moves: [],
    showStatus(message) { this.status = message },
    clearStatus() { this.status = null },
    updateControls() {},
    goTo(index) {
      this.moves.push(index)
      this.currentIndex = index
      this.warned = false
    }
  })
  return { controller, completion }
}

test("Next on a material that has not been started warns once with its hint, then moves on", async () => {
  const { controller, completion } = deck({ locked: true })

  await controller.next()
  assert.equal(controller.status, "Play the video to mark it complete.")
  assert.deepEqual(controller.moves, [])
  assert.equal(completion.calls, 0)

  await controller.next()
  assert.deepEqual(controller.moves, [ 1 ])
})

test("Next on a started material marks it complete without a warning", async () => {
  const { controller, completion } = deck({ locked: false })

  await controller.next()
  assert.equal(controller.status, null)
  assert.equal(completion.calls, 1)
  assert.deepEqual(controller.moves, [ 1 ])
})

test("Next on a material already marked complete neither warns nor saves", async () => {
  const { controller, completion } = deck({ locked: true })
  delete controller.stepTargets[0].dataset.lessonSlidesAcknowledgeUrl

  await controller.next()
  assert.equal(controller.status, null)
  assert.equal(completion.calls, 0)
  assert.deepEqual(controller.moves, [ 1 ])
})
