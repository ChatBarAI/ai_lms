import { Controller } from "@hotwired/stimulus"
import { lockBodyScroll, unlockBodyScroll } from "controllers/scroll_lock"
import { AvatarTabGuard } from "controllers/avatar_tab_guard"
import { showMessage } from "controllers/status_message"

export const MUTED_WHILE_AWAY = "Your microphone was muted while you were away. Press the mic button to unmute."
export const MUTED_BY_STUDENT = "Your microphone is muted. Press the mic button to unmute."

// Shared shell for the avatar tutors (Anam, Tavus): launcher, popup/drawer/inline panel,
// microphone permission check, mute button and hidden-tab guard.
// Not a registered controller (no _controller suffix); each provider extends it and provides:
//   startStreaming() / stopStreaming()  -> connect and disconnect the provider call
//   setMuted(muted) / isMuted()          -> microphone control, also used by AvatarTabGuard
// Stimulus merges these static targets and values with the subclass's own.
export class AvatarTutorController extends Controller {
  static targets = ["overlay", "panel", "openButton", "micStatus", "video", "muteButton", "status"]
  static values = {
    displayMode: String,
    sdkUrl: String,
    hiddenTimeout: { type: Number, default: 30 }
  }

  connect() {
    // Bumped by subclasses when a call starts or stops, so stale async work can bail out.
    this.generation = (this.generation || 0) + 1

    this.applyStyle()

    this.onEscape = (event) => {
      if (event.key === "Escape" && this.tutorOpen()) this.close()
    }
    this.onClose = () => this.close()
    this.onResize = () => {
      if (this.tutorOpen()) this.applyPresentation()
    }

    document.addEventListener("keydown", this.onEscape)
    document.addEventListener("turbo:before-visit", this.onClose)
    document.addEventListener("turbo:before-cache", this.onClose)
    window.addEventListener("pagehide", this.onClose)
    window.addEventListener("resize", this.onResize)

    this.tabGuard = new AvatarTabGuard(this, this.hiddenTimeoutValue)
  }

  disconnect() {
    document.removeEventListener("keydown", this.onEscape)
    document.removeEventListener("turbo:before-visit", this.onClose)
    document.removeEventListener("turbo:before-cache", this.onClose)
    window.removeEventListener("pagehide", this.onClose)
    window.removeEventListener("resize", this.onResize)
    this.tabGuard?.destroy()

    this.stopStreaming()
    this.unlockBody()
  }

  async openWithMicGate() {
    if (!this.hasOpenButtonTarget || this.openButtonTarget.disabled) return

    const generation = this.generation
    this.openButtonTarget.disabled = true
    this.setMicStatus("")

    try {
      const ok = await this.ensureMicAccess()
      if (generation !== this.generation) return
      if (!ok) {
        const state = await this.micPermissionState()
        if (state === "denied") {
          this.setMicStatus("Microphone permission is blocked. Allow microphone access in your browser site settings, then try again.")
        } else {
          this.setMicStatus("Could not access the microphone. Please try again.")
        }
        return
      }

      await this.open()
    } finally {
      this.openButtonTarget.disabled = false
    }
  }

  async open() {
    if (!this.hasOverlayTarget) return

    this.overlayTarget.classList.remove("hidden")
    this.applyPresentation()
    await this.startStreaming()
  }

  async close() {
    if (this.hasOverlayTarget) {
      this.overlayTarget.classList.add("hidden")
    }

    this.unlockBody()
    await this.stopStreaming()
  }

  applyStyle() {
    if (!this.hasPanelTarget) return

    const popup = ["top-1/2", "left-1/2", "-translate-x-1/2", "-translate-y-1/2", "w-[min(92vw,760px)]", "h-[min(88vh,860px)]", "rounded-lg"]
    const drawer = ["top-0", "right-0", "h-full", "w-[min(92vw,540px)]", "rounded-none"]
    const inline = ["ai-tutor-inline-panel", "rounded-none"]
    let style = popup
    if (this.displayModeValue === "drawer" || (this.displayModeValue === "inline" && !this.inlineAvailable)) style = drawer
    if (this.displayModeValue === "inline" && this.inlineAvailable) style = inline

    popup.concat(drawer, inline).forEach((klass) => this.panelTarget.classList.remove(klass))
    style.forEach((klass) => this.panelTarget.classList.add(klass))
  }

  applyPresentation() {
    this.applyStyle()
    const inline = this.displayModeValue === "inline" && this.inlineAvailable
    this.overlayTarget.classList.toggle("ai-tutor-inline-overlay", inline)
    this.overlayTarget.setAttribute("aria-modal", inline ? "false" : "true")
    document.body.classList.toggle("ai-tutor-inline-active", inline)
    if (inline) {
      unlockBodyScroll(this)
    } else {
      lockBodyScroll(this)
    }
  }

  get inlineAvailable() {
    return window.matchMedia("(min-width: 960px)").matches
  }

  unlockBody() {
    unlockBodyScroll(this)
    document.body.classList.remove("ai-tutor-inline-active")
    if (this.hasOverlayTarget) this.overlayTarget.classList.remove("ai-tutor-inline-overlay")
  }

  // AvatarTabGuard host methods (isMuted/setMuted come from the provider).
  tutorOpen() {
    return this.hasOverlayTarget && !this.overlayTarget.classList.contains("hidden")
  }

  mutedWhileAway() {
    this.setStatus(MUTED_WHILE_AWAY, "warning")
  }

  async endForHiddenTab() {
    await this.close()
    this.setMicStatus("The AI tutor closed because you left the tab.", "warning")
  }

  // Icon-only button: the label lives in aria-label/title, and aria-pressed swaps the icon.
  // Muting shows a reminder under the avatar (the amber away notice takes precedence);
  // unmuting clears either mute message.
  showMuted(muted) {
    const current = this.hasStatusTarget ? this.statusTarget.textContent : ""
    if (muted && current !== MUTED_WHILE_AWAY) this.setStatus(MUTED_BY_STUDENT)
    if (!muted && (current === MUTED_WHILE_AWAY || current === MUTED_BY_STUDENT)) this.setStatus("")
    const label = muted ? "Unmute microphone" : "Mute microphone"
    this.muteButtonTarget.setAttribute("aria-pressed", String(muted))
    this.muteButtonTarget.setAttribute("aria-label", label)
    this.muteButtonTarget.setAttribute("title", label)
  }

  // Message under the avatar in the open panel.
  setStatus(text, tone = "info") {
    if (this.hasStatusTarget) showMessage(this.statusTarget, text, tone)
  }

  // Message under the launcher button, shown while the panel is closed.
  setMicStatus(text, tone = "error") {
    if (this.hasMicStatusTarget) showMessage(this.micStatusTarget, text, tone)
  }

  async micPermissionState() {
    if (!navigator.permissions || typeof navigator.permissions.query !== "function") return null

    try {
      const permission = await navigator.permissions.query({ name: "microphone" })
      return permission ? permission.state : null
    } catch (_error) {
      return null
    }
  }

  async requestMicAccess() {
    if (!navigator.mediaDevices || typeof navigator.mediaDevices.getUserMedia !== "function") return true

    try {
      const stream = await navigator.mediaDevices.getUserMedia({ audio: true })
      if (stream && typeof stream.getTracks === "function") {
        stream.getTracks().forEach((track) => track.stop())
      }
      return true
    } catch (_error) {
      return false
    }
  }

  async ensureMicAccess() {
    const state = await this.micPermissionState()
    if (state === "granted") return true

    const grantedByRequest = await this.requestMicAccess()
    if (!grantedByRequest) return false

    const nextState = await this.micPermissionState()
    if (nextState === null) return true
    return nextState === "granted"
  }
}
