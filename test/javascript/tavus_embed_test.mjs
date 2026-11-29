import assert from "node:assert/strict"
import test from "node:test"
import vm from "node:vm"
import { loadAvatarTutor } from "./support/avatar_tutor_loader.mjs"
const deferred = () => {
  let resolve
  const promise = new Promise((r) => { resolve = r })
  return { promise, resolve }
}
function setup() {
  const requests = []
  const events = {}
  const call = {
    destroyed: 0, joined: null,
    on(name, handler) { events[name] = handler },
    async join(options) { this.joined = options },
    async setLocalAudio(enabled) { this.audioEnabled = enabled },
    async destroy() { this.destroyed++; events["left-meeting"]?.() }
  }
  let frames = 0
  let callOptions
  class FakeMediaStream {
    constructor() { this.tracks = [] }
    getTracks() { return [...this.tracks] }
    addTrack(track) { this.tracks.push(track) }
    removeTrack(track) { this.tracks = this.tracks.filter((existing) => existing !== track) }
  }
  const button = () => ({
    disabled: true, textContent: "", attributes: {}, hidden: true,
    setAttribute(key, value) { this.attributes[key] = value },
    get classList() { return { add: () => { this.hidden = true }, remove: () => { this.hidden = false } } }
  })
  const video = { srcObject: null, paused: false, async play() {}, pause() { this.paused = true } }
  const response = { ok: true, async json() { return { conversation_url: "https://tavus.daily.co/c1", meeting_token: "token", close_token: "signed", participant_name: "Account Name" } } }
  const context = vm.createContext({
    Controller: class {},
    MediaStream: FakeMediaStream,
    window: { Daily: {
      createCallObject(options) { frames++; callOptions = options; return call },
      createFrame() { throw new Error("Prebuilt UI must not be used") }
    } },
    document: { querySelector() { return { content: "csrf" } } },
    fetch: async (url, options) => { requests.push({ url, ...options }); return options.method === "POST" ? response : { ok: true } }
  })
  const Klass = loadAvatarTutor("tavus_embed_controller.js", context)
  const controller = Object.assign(new Klass(), {
    generation: 0, starting: false, session: null,
    startUrlValue: "/call", endUrlValue: "/call",
    videoTarget: video, muteButtonTarget: button(), playButtonTarget: button(),
    setStatus(text) { this.status = text }, setMicStatus(text) { this.micStatus = text },
    async close() { await this.stopStreaming() }
  })
  return { controller, call, context, requests, response, events, video, frames: () => frames, callOptions: () => callOptions }
}

test("starts a private call and ends it once when destroyed", async () => {
  const { controller, call, requests } = setup()
  await controller.startStreaming()
  assert.equal(call.joined.token, "token")
  assert.equal(call.joined.userName, "Account Name")
  assert.equal(call.joined.startVideoOff, true)
  assert.equal(requests[0].headers["X-CSRF-Token"], "csrf")
  await controller.stopStreaming()
  await controller.stopStreaming()
  assert.equal(call.destroyed, 1)
  assert.equal(requests.filter((r) => r.method === "DELETE").length, 1)
  assert.equal(requests[1].keepalive, true)
  assert.equal(JSON.parse(requests[1].body).close_token, "signed")
})

test("closing while the server creates a conversation cleans up without joining", async () => {
  const { controller, context, requests, response, frames } = setup()
  const pending = deferred()
  const requested = deferred()
  context.fetch = async (url, options) => {
    requests.push({ url, ...options })
    if (options.method === "POST") {
      requested.resolve()
      return pending.promise
    }
    return { ok: true }
  }
  const starting = controller.startStreaming()
  await requested.promise
  await controller.stopStreaming()
  pending.resolve(response)
  await starting
  assert.equal(frames(), 0)
  assert.equal(requests.filter((r) => r.method === "DELETE").length, 1)
})

test("failed join ends the server call and allows a fresh attempt", async () => {
  const { controller, call, requests } = setup()
  call.join = async () => { throw new Error("Microphone unavailable") }
  await controller.startStreaming()
  assert.equal(controller.session, null)
  assert.equal(controller.starting, false)
  assert.equal(call.destroyed, 1)
  assert.equal(requests.filter((r) => r.method === "DELETE").length, 1)
  assert.match(controller.status, /Could not start avatar/)
})

test("duplicate starts do not create extra paid calls", async () => {
  const { controller, requests } = setup()
  await Promise.all([controller.startStreaming(), controller.startStreaming()])
  assert.equal(requests.filter((r) => r.method === "POST").length, 1)
})

test("closing before SDK load completes never creates a paid call", async () => {
  const { controller, requests, frames } = setup()
  const starting = controller.startStreaming()
  await controller.stopStreaming()
  await starting
  assert.equal(frames(), 0)
  assert.equal(requests.length, 0)
})

test("custom call renders only remote tracks and replaces reconnected tracks", async () => {
  const { controller, events, video, callOptions } = setup()
  await controller.startStreaming()
  assert.equal(callOptions().videoSource, false)
  const local = { kind: "video", id: "local" }
  const audio = { kind: "audio", id: "audio" }
  const first = { kind: "video", id: "first" }
  const replacement = { kind: "video", id: "replacement" }
  events["track-started"]({ participant: { local: true }, track: local })
  assert.equal(video.srcObject, null)
  events["track-started"]({ participant: { local: false }, track: audio })
  events["track-started"]({ participant: { local: false }, track: first })
  events["track-started"]({ participant: { local: false }, track: replacement })
  assert.deepEqual(video.srcObject.getTracks(), [audio, replacement])
  events["track-stopped"]({ participant: { local: false }, track: replacement })
  assert.deepEqual(video.srcObject.getTracks(), [audio])
  await controller.stopStreaming()
  assert.equal(video.srcObject, null)
  assert.equal(video.paused, true)
  events["track-started"]({ participant: { local: false }, track: first })
  assert.equal(video.srcObject, null)
})

test("microphone control mutes and unmutes without opening settings", async () => {
  const { controller, call } = setup()
  await controller.startStreaming()
  await controller.toggleMute()
  assert.equal(call.audioEnabled, false)
  assert.equal(controller.muteButtonTarget.attributes["aria-label"], "Unmute microphone")
  await controller.toggleMute()
  assert.equal(call.audioEnabled, true)
  assert.equal(controller.muteButtonTarget.attributes["aria-label"], "Mute microphone")
  await controller.stopStreaming()
  assert.equal(controller.muteButtonTarget.disabled, true)
})

test("blocked autoplay offers a direct play button", async () => {
  const { controller, video } = setup()
  await controller.startStreaming()
  video.play = async () => { throw new Error("Autoplay blocked") }
  await controller.playAvatar()
  assert.equal(controller.playButtonTarget.hidden, false)
  video.play = async () => {}
  await controller.playAvatar()
  assert.equal(controller.playButtonTarget.hidden, true)
})

test("setMuted turns local audio off and on, and isMuted reports it", async () => {
  const { controller, call } = setup()
  assert.equal(controller.isMuted(), null)
  await controller.startStreaming()
  assert.equal(controller.isMuted(), false)
  await controller.setMuted(true)
  assert.equal(call.audioEnabled, false)
  assert.equal(controller.isMuted(), true)
  assert.equal(controller.muteButtonTarget.attributes["aria-pressed"], "true")
  await controller.setMuted(false)
  assert.equal(call.audioEnabled, true)
  assert.equal(controller.isMuted(), false)
  await controller.stopStreaming()
})

test("ending for a hidden tab ends the call and explains why", async () => {
  const { controller, call } = setup()
  await controller.startStreaming()
  await controller.endForHiddenTab()
  assert.equal(call.destroyed, 1)
  assert.equal(controller.micStatus, "The AI tutor closed because you left the tab.")
})

test("away message shows under the avatar and clears when the student unmutes", async () => {
  const { controller, call } = setup()
  const status = { textContent: "" }
  Object.assign(controller, { hasStatusTarget: true, statusTarget: status, setStatus(text) { status.textContent = text || "" } })
  await controller.startStreaming()
  await controller.setMuted(true)
  controller.mutedWhileAway()
  assert.equal(status.textContent, "Your microphone was muted while you were away. Press the mic button to unmute.")
  controller.muteButtonTarget.disabled = false
  await controller.toggleMute()
  assert.equal(call.audioEnabled, true)
  assert.equal(status.textContent, "")
  await controller.stopStreaming()
})

test("Tavus shows the mute reminder and clears it on unmute", async () => {
  const { controller } = setup()
  const status = { textContent: "" }
  Object.assign(controller, { hasStatusTarget: true, statusTarget: status, setStatus(text) { status.textContent = text || "" } })
  await controller.startStreaming()
  await controller.toggleMute()
  assert.equal(status.textContent, "Your microphone is muted. Press the mic button to unmute.")
  await controller.toggleMute()
  assert.equal(status.textContent, "")
  await controller.stopStreaming()
})
