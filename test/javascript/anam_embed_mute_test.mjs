import assert from "node:assert/strict"
import test from "node:test"
import vm from "node:vm"
import { loadAvatarTutor } from "./support/avatar_tutor_loader.mjs"

function setup() {
  const client = {
    muted: false,
    async streamToVideoElement() {},
    async stopStreaming() {},
    addListener() {},
    getInputAudioState() { return { isMuted: this.muted, permissionState: "granted" } },
    muteInputAudio() { this.muted = true; return this.getInputAudioState() },
    unmuteInputAudio() { this.muted = false; return this.getInputAudioState() }
  }
  const button = {
    disabled: true, attributes: {},
    setAttribute(key, value) { this.attributes[key] = value }
  }
  const context = vm.createContext({ Controller: class {}, window: {}, document: {} })
  const Klass = loadAvatarTutor("anam_embed_controller.js", context)
  const controller = Object.assign(new Klass(), {
    anamClient: null, streaming: false,
    sessionTokenValue: "token",
    sdk: { createClient: () => client, AnamEvent: {} },
    hasVideoTarget: true, videoTarget: { id: "video" },
    hasMuteButtonTarget: true, muteButtonTarget: button,
    setStatus(text) { this.status = text }
  })
  return { controller, client, button }
}

test("mute button is enabled once streaming and toggles the microphone", async () => {
  const { controller, client, button } = setup()
  await controller.startStreaming()
  assert.equal(button.disabled, false)

  controller.toggleMute()
  assert.equal(client.muted, true)
  assert.equal(button.attributes["aria-label"], "Unmute microphone")
  assert.equal(button.attributes.title, "Unmute microphone")
  assert.equal(button.attributes["aria-pressed"], "true")

  controller.toggleMute()
  assert.equal(client.muted, false)
  assert.equal(button.attributes["aria-label"], "Mute microphone")
  assert.equal(button.attributes["aria-pressed"], "false")
})

test("stopping resets and disables the mute button", async () => {
  const { controller, button } = setup()
  await controller.startStreaming()
  controller.toggleMute()
  await controller.stopStreaming()
  assert.equal(button.disabled, true)
  assert.equal(button.attributes["aria-label"], "Mute microphone")
  assert.equal(button.attributes["aria-pressed"], "false")
  controller.toggleMute()
  assert.equal(button.attributes["aria-pressed"], "false")
})

test("a failed mute shows a status message", async () => {
  const { controller, client } = setup()
  await controller.startStreaming()
  client.muteInputAudio = () => { throw new Error("no track") }
  controller.toggleMute()
  assert.equal(controller.status, "Could not change the microphone. Please try again.")
})

test("setMuted and isMuted drive the tab guard", async () => {
  const { controller, client, button } = setup()
  assert.equal(controller.isMuted(), null)
  await controller.startStreaming()
  assert.equal(controller.isMuted(), false)
  controller.setMuted(true)
  assert.equal(client.muted, true)
  assert.equal(button.attributes["aria-pressed"], "true")
  controller.setMuted(false)
  assert.equal(controller.isMuted(), false)
})

test("ending for a hidden tab closes the tutor and explains why", async () => {
  const { controller } = setup()
  let closed = false
  controller.close = async () => { closed = true }
  controller.setMicStatus = (text) => { controller.micStatus = text }
  await controller.endForHiddenTab()
  assert.equal(closed, true)
  assert.equal(controller.micStatus, "The AI tutor closed because you left the tab.")
})

test("away message shows under the avatar and clears when the student unmutes", async () => {
  const { controller, client } = setup()
  const status = { textContent: "" }
  Object.assign(controller, { hasStatusTarget: true, statusTarget: status, setStatus(text) { status.textContent = text || "" } })
  await controller.startStreaming()
  controller.setMuted(true)
  controller.mutedWhileAway()
  assert.equal(status.textContent, "Your microphone was muted while you were away. Press the mic button to unmute.")
  controller.toggleMute()
  assert.equal(client.muted, false)
  assert.equal(status.textContent, "")
})

test("status messages share one box, coloured by tone, and hide when empty", async () => {
  const { controller } = setup()
  const classes = new Set(["hidden", "rounded", "border", "text-xs"])
  const status = {
    textContent: "",
    classList: { toggle(name, on) { on ? classes.add(name) : classes.delete(name) } }
  }
  delete controller.setStatus
  Object.assign(controller, { hasStatusTarget: true, statusTarget: status })

  controller.setStatus("Connecting avatar...")
  assert.ok(classes.has("bg-gray-50") && !classes.has("hidden"))
  controller.setStatus("Connected. Start speaking.", "success")
  assert.ok(classes.has("bg-green-50") && !classes.has("bg-gray-50"))

  await controller.startStreaming()
  controller.setMuted(true)
  controller.mutedWhileAway()
  assert.ok(classes.has("bg-amber-50") && classes.has("text-amber-800") && !classes.has("bg-green-50"))
  controller.toggleMute()
  assert.equal(status.textContent, "")
  assert.ok(classes.has("hidden") && !classes.has("bg-amber-50"))

  controller.setStatus("Could not start avatar. Please try again.", "error")
  assert.ok(classes.has("bg-red-50") && classes.has("text-red-800") && !classes.has("hidden"))
  assert.ok(classes.has("rounded") && classes.has("border"))
})

test("leaving the tab shows an amber notice under the launcher; mic errors stay red", async () => {
  const { controller } = setup()
  const classes = new Set(["hidden"])
  const micStatus = {
    textContent: "",
    classList: { toggle(name, on) { on ? classes.add(name) : classes.delete(name) } }
  }
  Object.assign(controller, { hasMicStatusTarget: true, micStatusTarget: micStatus, close: async () => {} })
  await controller.endForHiddenTab()
  assert.equal(micStatus.textContent, "The AI tutor closed because you left the tab.")
  assert.ok(classes.has("bg-amber-50") && classes.has("text-amber-800") && !classes.has("hidden"))

  controller.setMicStatus("Could not access the microphone. Please try again.")
  assert.ok(classes.has("bg-red-50") && !classes.has("bg-amber-50"))
  controller.setMicStatus("")
  assert.ok(classes.has("hidden"))
})

test("muting with the mic button shows a grey reminder that unmuting clears", async () => {
  const { controller } = setup()
  const classes = new Set(["hidden"])
  const status = {
    textContent: "",
    classList: { toggle(name, on) { on ? classes.add(name) : classes.delete(name) } }
  }
  delete controller.setStatus
  Object.assign(controller, { hasStatusTarget: true, statusTarget: status })
  await controller.startStreaming()
  controller.setStatus("Connected. Start speaking.", "success")

  controller.toggleMute()
  assert.equal(status.textContent, "Your microphone is muted. Press the mic button to unmute.")
  assert.ok(classes.has("bg-gray-50") && !classes.has("bg-green-50"))

  controller.toggleMute()
  assert.equal(status.textContent, "")
  assert.ok(classes.has("hidden"))
})

test("the amber away notice is not replaced by the mute reminder", async () => {
  const { controller } = setup()
  const status = { textContent: "", classList: { toggle() {} } }
  delete controller.setStatus
  Object.assign(controller, { hasStatusTarget: true, statusTarget: status })
  await controller.startStreaming()
  controller.setMuted(true)
  controller.mutedWhileAway()
  controller.showMuted(true)
  assert.equal(status.textContent, "Your microphone was muted while you were away. Press the mic button to unmute.")
})
