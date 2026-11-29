import { AvatarTutorController } from "controllers/avatar_tutor_base"

let dailySdkPromise = null
// Fallback only; the page passes the version chosen in Admin -> Site settings -> Integration.
const DEFAULT_DAILY_JS_URL = "https://unpkg.com/@daily-co/daily-js@0.94.0/dist/daily.js"

// Daily is a global script, so the first version loaded serves the page until a full reload.
function loadDailySdk(url = DEFAULT_DAILY_JS_URL) {
  if (window.Daily) return Promise.resolve(window.Daily)
  if (!dailySdkPromise) {
    dailySdkPromise = new Promise((resolve, reject) => {
      const script = document.createElement("script")
      script.src = url
      script.async = true
      script.onload = () => window.Daily ? resolve(window.Daily) : reject(new Error("Daily unavailable"))
      script.onerror = () => { script.remove(); reject(new Error("Daily unavailable")) }
      document.head.appendChild(script)
    }).catch((error) => { dailySdkPromise = null; throw error })
  }
  return dailySdkPromise
}

// Tavus avatar tutor: the server starts a private Tavus conversation and this joins it
// as a custom Daily call, rendering only the avatar's remote tracks.
export default class extends AvatarTutorController {
  static targets = ["playButton"]
  static values = { startUrl: String, endUrl: String }

  connect() {
    this.session = null
    this.starting = false
    this.startingGeneration = null
    super.connect()
  }

  async startStreaming() {
    if (this.session || this.starting) return
    const generation = ++this.generation
    this.starting = true
    this.startingGeneration = generation
    this.setStatus("Connecting avatar...")
    let session = null
    try {
      await this.stopping
      const Daily = await loadDailySdk(this.sdkUrlValue || DEFAULT_DAILY_JS_URL)
      if (generation !== this.generation) return
      const response = await fetch(this.startUrlValue, {
        method: "POST", headers: this.requestHeaders(), credentials: "same-origin"
      })
      if (!response.ok) throw new Error("Conversation could not start")
      const conversation = await response.json()
      session = { closeToken: conversation.close_token, call: null, stream: new MediaStream(), muted: false }
      if (generation !== this.generation) {
        await this.endSession(session)
        return
      }
      this.session = session
      session.call = Daily.createCallObject({ videoSource: false })
      session.call.on("track-started", ({ participant, track }) => {
        if (this.session !== session || !participant || participant.local || !track) return
        this.attachTrack(session, track)
      })
      session.call.on("track-stopped", ({ participant, track }) => {
        if (this.session === session && participant && !participant.local && track) session.stream.removeTrack(track)
      })
      session.call.on("left-meeting", () => { if (this.session === session) void this.close() })
      session.call.on("participant-left", ({ participant }) => {
        if (this.session === session && participant && !participant.local) void this.close()
      })
      session.call.on("error", () => {
        if (this.session !== session) return
        void this.stopStreaming().then(() => {
          if (!this.session) this.setStatus("The avatar disconnected. Close and reopen to try again.", "error")
        })
      })
      await session.call.join({
        url: conversation.conversation_url,
        token: conversation.meeting_token,
        // Keep the account name on the participant without showing a lobby.
        userName: conversation.participant_name?.trim() || "Guest",
        startVideoOff: true
      })
      if (generation === this.generation) {
        this.muteButtonTarget.disabled = false
        this.setStatus("Connected. Start speaking.", "success")
      }
    } catch (_error) {
      if (this.session === session) this.session = null
      if (session) await this.endSession(session)
      if (generation === this.generation) this.setStatus("Could not start avatar. Close and reopen to try again.", "error")
    } finally {
      if (this.startingGeneration === generation) this.starting = false
    }
  }

  attachTrack(session, track) {
    // Replace reconnected tracks of the same kind, matching the ChatBar SDK.
    session.stream.getTracks()
      .filter((existing) => existing.kind === track.kind && existing !== track)
      .forEach((existing) => session.stream.removeTrack(existing))
    if (!session.stream.getTracks().includes(track)) session.stream.addTrack(track)
    this.videoTarget.srcObject = session.stream
    this.playAvatar(session)
  }

  async playAvatar(session = this.session) {
    if (!session || this.session !== session) return
    try {
      await this.videoTarget.play()
      if (this.session === session) this.playButtonTarget.classList.add("hidden")
    } catch (_error) {
      if (this.session === session) this.playButtonTarget.classList.remove("hidden")
    }
  }

  resumePlayback() {
    void this.playAvatar()
  }

  async toggleMute() {
    const session = this.session
    if (!session || this.muteButtonTarget.disabled) return
    this.muteButtonTarget.disabled = true
    try {
      await this.setMuted(!session.muted)
    } catch (_error) {
      if (this.session === session) this.setStatus("Could not change the microphone. Please try again.", "error")
    } finally {
      if (this.session === session) this.muteButtonTarget.disabled = false
    }
  }

  async setMuted(muted) {
    const session = this.session
    if (!session || session.muted === muted) return
    await session.call.setLocalAudio(!muted)
    if (this.session !== session) return
    session.muted = muted
    this.showMuted(muted)
  }

  isMuted() {
    return this.session ? this.session.muted : null
  }

  async stopStreaming() {
    this.tabGuard?.reset()
    const generation = ++this.generation
    const session = this.session
    this.session = null
    if (session) {
      this.stopping = this.endSession(session)
      await this.stopping
    }
    if (generation === this.generation) this.setStatus("")
  }

  async endSession(session) {
    if (session.ending) return session.ending
    session.ending = (async () => {
      if (this.videoTarget.srcObject === session.stream) {
        this.videoTarget.pause()
        this.videoTarget.srcObject = null
      }
      if (!this.session || this.session === session) {
        this.muteButtonTarget.disabled = true
        this.showMuted(false)
        this.playButtonTarget.classList.add("hidden")
      }
      // Send cleanup before awaiting Daily; keepalive also works during navigation.
      const ending = fetch(this.endUrlValue, {
        method: "DELETE", credentials: "same-origin", keepalive: true,
        headers: this.requestHeaders(), body: JSON.stringify({ close_token: session.closeToken })
      }).then((response) => {
        if (!response.ok) this.setMicStatus("The call could not be ended immediately. It will close automatically after you leave.", "warning")
      }).catch(() => {})
      try { await session.call?.destroy() } catch (_error) { /* Already left. */ }
      await ending
    })()
    return session.ending
  }

  requestHeaders() {
    return {
      "Content-Type": "application/json", Accept: "application/json",
      "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content || ""
    }
  }
}
