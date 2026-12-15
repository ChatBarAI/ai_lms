import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import test from "node:test"
import vm from "node:vm"

const source = readFileSync(new URL("../../app/javascript/controllers/lessons_sortable_controller.js", import.meta.url), "utf8")

// Minimal list: children are { dataset: { lessonId } }; appendChild / insertBefore move them.
function list(ids) {
  const element = {
    children: [],
    inserted: [],
    removeChild(el) { this.children = this.children.filter((c) => c !== el) },
    appendChild(el) { this.removeChild(el); this.children.push(el) },
    insertBefore(el, ref) {
      this.removeChild(el)
      const i = ref ? this.children.indexOf(ref) : -1
      i < 0 ? this.children.push(el) : this.children.splice(i, 0, el)
    },
    querySelectorAll() { return [] },
    insertAdjacentElement(_pos, el) { this.inserted.push(el) }
  }
  ids.forEach((id) => element.appendChild({ dataset: { lessonId: String(id) }, querySelector: () => null }))
  return element
}

function controller({ ids = [1, 2, 3, 4], reloadOnError = true, errorMessage = "", responses } = {}) {
  const requests = []
  const reloads = []
  const fetch = (_url, opts) => new Promise((resolve) => {
    requests.push({ ids: JSON.parse(opts.body).ids, resolve })
  })
  const document = {
    querySelector: () => null,
    addEventListener() {},
    removeEventListener() {},
    createElement: () => ({ setAttribute() {}, remove() { this.removed = true } })
  }
  const Controller = vm.runInNewContext(source
    .replace(/^import .*\n/gm, "")
    .replace("export default class", "globalThis.Sortable = class"), {
    Controller: class {},
    fetch,
    document,
    window: { location: { reload: () => reloads.push(true) } },
    WeakMap,
    Map
  })
  const element = list(ids)
  const instance = Object.assign(new Controller(), {
    element,
    urlValue: "/reorder",
    reloadOnErrorValue: reloadOnError,
    errorMessageValue: errorMessage
  })
  instance.attachItem = () => {}
  instance.connect()
  return { instance, element, requests, reloads }
}

const order = (element) => element.children.map((c) => c.dataset.lessonId)
const move = (element, from, to) => element.insertBefore(element.children[from], element.children[to] ?? null)
const tick = () => new Promise((r) => setImmediate(r))

test("sends one request at a time and then the latest order", async () => {
  const { instance, element, requests } = controller()
  move(element, 0, 2)          // 2 1 3 4
  instance.persist()
  move(element, 1, 3)          // 2 3 1 4
  instance.persist()
  move(element, 2, 4)          // 2 3 4 1
  const done = instance.persist()
  await tick()
  assert.equal(requests.length, 1)
  assert.deepEqual(requests[0].ids, ["2", "1", "3", "4"])

  requests[0].resolve({ ok: true })
  await tick()
  assert.equal(requests.length, 2)
  assert.deepEqual(requests[1].ids, ["2", "3", "4", "1"])

  requests[1].resolve({ ok: true })
  await done
  assert.equal(requests.length, 2)
  assert.deepEqual([...instance.savedIds], ["2", "3", "4", "1"])
})

test("skips the request when the order is back to the saved one", async () => {
  const { instance, element, requests } = controller()
  move(element, 0, 2)
  move(element, 1, 0)
  await instance.persist()
  assert.equal(requests.length, 0)
})

test("reloads on failure by default", async () => {
  const { instance, element, requests, reloads } = controller()
  move(element, 0, 2)
  const done = instance.persist()
  requests[0].resolve({ ok: false })
  await done
  assert.equal(reloads.length, 1)
})

test("without reload, restores the last saved order and shows the message", async () => {
  const { instance, element, requests, reloads } = controller({ reloadOnError: false, errorMessage: "Not saved" })
  move(element, 0, 2)          // 2 1 3 4, saved
  let done = instance.persist()
  requests[0].resolve({ ok: true })
  await done

  move(element, 0, 4)          // 1 3 4 2, fails
  done = instance.persist()
  move(element, 0, 4)          // queued meanwhile, dropped after the failure
  instance.persist()
  requests[1].resolve(null)
  await done
  await tick()

  assert.equal(reloads.length, 0)
  assert.equal(requests.length, 2)
  assert.deepEqual(order(element), ["2", "1", "3", "4"])
  assert.equal(element.inserted.length, 1)
  assert.equal(element.inserted[0].textContent, "Not saved")

  move(element, 0, 2)
  instance.persist()
  assert.equal(element.inserted[0].removed, true)
})
