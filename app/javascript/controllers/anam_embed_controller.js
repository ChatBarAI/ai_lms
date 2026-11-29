import { AvatarTutorController } from "controllers/avatar_tutor_base"

// Fallback only; the page passes the version chosen in Admin -> Site settings -> Integration.
const DEFAULT_ANAM_SDK_URL = "https://esm.sh/@anam-ai/js-sdk@4.29.3"
const anamSdkPromises = new Map()

function loadAnamSdk(url) {
  if (!anamSdkPromises.has(url)) {
    anamSdkPromises.set(url, import(url).catch((error) => { anamSdkPromises.delete(url); throw error }))
  }
  return anamSdkPromises.get(url)
}

// Anam avatar tutor: streams with a short-lived session token minted on the lesson page.
export default class extends AvatarTutorController {
  static values = { sessionToken: String }

  connect() {
    this.anamClient = null
    this.streaming = false
    this.sdk = null
    super.connect()
  }

  async startStreaming() {
    if (this.streaming) return

    const token = (this.sessionTokenValue || "").trim()
    if (!token) {
      this.setStatus("Avatar configuration is missing.", "error")
      return
    }

    try {
      this.setStatus("Connecting avatar...")
      this.sdk = this.sdk || await loadAnamSdk(this.sdkUrlValue || DEFAULT_ANAM_SDK_URL)

      const { createClient, AnamEvent } = this.sdk
      this.anamClient = createClient(token)
      this.anamClient.addListener(AnamEvent.CONNECTION_ESTABLISHED, () => this.setStatus("Connected. Start speaking.", "success"))
      this.anamClient.addListener(AnamEvent.CONNECTION_CLOSED, () => this.setStatus("Connection closed."))

      const videoEl = this.hasVideoTarget ? this.videoTarget : null
      if (!videoEl || !videoEl.id) {
        this.setStatus("Avatar video is not available.", "error")
        return
      }

      await this.anamClient.streamToVideoElement(videoEl.id)
      this.streaming = true
      this.resetMuteButton(false)
    } catch (error) {
      this.streaming = false
      this.setStatus("Could not start avatar. Please try again.", "error")
      if (window.console) console.warn("[ai-lms] Anam stream failed", error)
    }
  }

  async stopStreaming() {
    this.tabGuard?.reset()
    if (!this.anamClient) {
      this.streaming = false
      return
    }

    try {
      await this.anamClient.stopStreaming()
    } catch (_error) {
      // Ignore shutdown errors while navigating away.
    } finally {
      this.anamClient = null
      this.streaming = false
      this.resetMuteButton(true)
      this.setStatus("")
    }
  }

  toggleMute() {
    if (!this.anamClient || !this.streaming || !this.hasMuteButtonTarget) return

    try {
      this.setMuted(!this.isMuted())
    } catch (_error) {
      this.setStatus("Could not change the microphone. Please try again.", "error")
    }
  }

  setMuted(muted) {
    if (!this.anamClient || !this.streaming) return
    const state = muted ? this.anamClient.muteInputAudio() : this.anamClient.unmuteInputAudio()
    if (this.hasMuteButtonTarget) this.showMuted(state.isMuted)
  }

  isMuted() {
    return this.anamClient && this.streaming ? this.anamClient.getInputAudioState().isMuted : null
  }

  resetMuteButton(disabled) {
    if (!this.hasMuteButtonTarget) return
    this.muteButtonTarget.disabled = disabled
    this.showMuted(false)
  }
}
