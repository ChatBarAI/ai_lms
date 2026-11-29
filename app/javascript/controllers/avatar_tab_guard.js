// Keeps an open avatar tutor from talking to an empty room when its browser tab is hidden.
// Hidden: mute the microphone straight away and start the timeout.
// Back before the timeout: the microphone stays muted and the student is told how to unmute.
// Still hidden at the timeout: end the session, which also stops the provider billing.
//
// The host controller provides:
//   tutorOpen()        -> true while the tutor panel is open (connecting or connected)
//   isMuted()          -> true/false once a call can be muted, null before then
//   setMuted(muted)    -> mute or unmute the call (may be async)
//   mutedWhileAway()   -> tell the student the microphone was muted while they were away
//   endForHiddenTab()  -> close the tutor and tell the student why
export class AvatarTabGuard {
  constructor(host, timeoutSeconds, doc = document) {
    this.host = host
    this.doc = doc
    this.timeoutMs = Math.max(0, Number(timeoutSeconds) || 0) * 1000
    this.timer = null
    this.autoMuted = false
    this.onVisibilityChange = () => this.update()
    doc.addEventListener("visibilitychange", this.onVisibilityChange)
  }

  destroy() {
    this.doc.removeEventListener("visibilitychange", this.onVisibilityChange)
    this.reset()
  }

  // Call when the tutor closes for any other reason.
  reset() {
    clearTimeout(this.timer)
    this.timer = null
    this.autoMuted = false
  }

  update() {
    if (this.doc.visibilityState === "hidden") {
      this.tabHidden()
    } else {
      this.tabVisible()
    }
  }

  tabHidden() {
    if (this.timer || !this.host.tutorOpen()) return

    if (this.host.isMuted() === false) {
      this.autoMuted = true
      this.mute(true)
    }
    this.timer = setTimeout(() => {
      this.timer = null
      this.autoMuted = false
      Promise.resolve(this.host.endForHiddenTab()).catch(() => {})
    }, this.timeoutMs)
  }

  tabVisible() {
    const wasAutoMuted = this.autoMuted && this.host.tutorOpen()
    this.reset()
    if (wasAutoMuted) this.host.mutedWhileAway()
  }

  mute(muted) {
    Promise.resolve().then(() => this.host.setMuted(muted)).catch(() => {})
  }
}
