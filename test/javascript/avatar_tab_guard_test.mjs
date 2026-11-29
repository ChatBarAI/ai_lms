import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import test from "node:test"
import vm from "node:vm"

const source = readFileSync(new URL("../../app/javascript/controllers/avatar_tab_guard.js", import.meta.url), "utf8")

function setup({ open = true, muted = false, timeout = 30 } = {}) {
  const timers = []
  const context = vm.createContext({
    Promise,
    setTimeout(fn, ms) { const t = { fn, ms, cleared: false }; timers.push(t); return t },
    clearTimeout(t) { if (t) t.cleared = true }
  })
  const AvatarTabGuard = vm.runInContext(source.replace("export class", "globalThis.AvatarTabGuard = class"), context)
  const doc = Object.assign(new EventTarget(), { visibilityState: "visible" })
  const host = {
    open, muted, calls: [], ended: 0, awayNotices: 0,
    tutorOpen() { return this.open },
    isMuted() { return this.open ? this.muted : null },
    setMuted(value) { this.calls.push(value); this.muted = value },
    mutedWhileAway() { this.awayNotices++ },
    endForHiddenTab() { this.ended++; this.open = false }
  }
  const guard = new AvatarTabGuard(host, timeout, doc)
  const flush = () => new Promise((resolve) => setImmediate(resolve))
  const setVisibility = async (state) => { doc.visibilityState = state; doc.dispatchEvent(new Event("visibilitychange")); await flush() }
  const fire = async () => { timers.filter((t) => !t.cleared).forEach((t) => { t.cleared = true; t.fn() }); await flush() }
  return { guard, host, timers, setVisibility, fire }
}

test("hiding the tab mutes at once and ends after the timeout", async () => {
  const { host, timers, setVisibility, fire } = setup({ timeout: 45 })
  await setVisibility("hidden")
  assert.deepEqual(host.calls, [true])
  assert.equal(timers[0].ms, 45000)
  assert.equal(host.ended, 0)
  await fire()
  assert.equal(host.ended, 1)
})

test("returning before the timeout keeps the session, stays muted and tells the student", async () => {
  const { host, timers, setVisibility } = setup()
  await setVisibility("hidden")
  await setVisibility("visible")
  assert.deepEqual(host.calls, [true])
  assert.equal(host.muted, true)
  assert.equal(host.awayNotices, 1)
  assert.equal(timers[0].cleared, true)
  assert.equal(host.ended, 0)
})

test("a student who had already muted stays muted on return", async () => {
  const { host, setVisibility, fire } = setup({ muted: true })
  await setVisibility("hidden")
  await setVisibility("visible")
  assert.deepEqual(host.calls, [])
  assert.equal(host.muted, true)
  assert.equal(host.awayNotices, 0)
  await fire()
  assert.equal(host.ended, 0)
})

test("does nothing while the tutor is closed", async () => {
  const { host, timers, setVisibility } = setup({ open: false })
  await setVisibility("hidden")
  assert.equal(timers.length, 0)
  assert.deepEqual(host.calls, [])
})

test("still connecting: no mute yet, but the timeout still ends it", async () => {
  const { host, setVisibility, fire } = setup()
  host.isMuted = () => null
  await setVisibility("hidden")
  assert.deepEqual(host.calls, [])
  await fire()
  assert.equal(host.ended, 1)
})

test("zero seconds ends straight away and reset cancels a pending end", async () => {
  const { guard, host, timers, setVisibility } = setup({ timeout: 0 })
  await setVisibility("hidden")
  assert.equal(timers[0].ms, 0)
  guard.reset()
  assert.equal(timers[0].cleared, true)
  assert.equal(host.ended, 0)
})

test("a failed mute does not stop the timeout", async () => {
  const { host, setVisibility, fire } = setup()
  host.setMuted = () => { throw new Error("no track") }
  await setVisibility("hidden")
  await fire()
  assert.equal(host.ended, 1)
})

test("destroy stops listening", async () => {
  const { guard, timers, setVisibility } = setup()
  guard.destroy()
  await setVisibility("hidden")
  assert.equal(timers.length, 0)
})
