import { Controller } from "@hotwired/stimulus"

// The example results under the login form: shows one at a time and moves on every 3 seconds. It waits while
// the mouse or keyboard focus is on it, and doesn't move by itself for people who turned motion off.
export default class extends Controller {
  static targets = ["slide", "dot"]
  static values = { interval: { type: Number, default: 3000 } }

  connect() {
    this.index = 0
    this.paused = false
    this.still = window.matchMedia("(prefers-reduced-motion: reduce)").matches
    this.start()
  }

  start() {
    clearInterval(this.timer)
    if (this.slideTargets.length > 1 && !this.still) this.timer = setInterval(() => this.next(), this.intervalValue)
  }

  disconnect() {
    clearInterval(this.timer)
  }

  // Stops while the mouse is on it, and starts a full wait again when it leaves.
  pause() {
    this.paused = true
    clearInterval(this.timer)
  }

  resume() {
    this.paused = false
    this.start()
  }

  next() {
    if (this.paused || document.hidden) return
    this.go((this.index + 1) % this.slideTargets.length)
  }

  show(event) {
    this.go(Number(event.currentTarget.dataset.index))
  }

  go(index) {
    this.index = index
    this.slideTargets.forEach((slide, i) => {
      const on = i === index
      slide.classList.toggle("opacity-100", on)
      slide.classList.toggle("opacity-0", !on)
      slide.classList.toggle("pointer-events-none", !on)
      if (on) { slide.removeAttribute("aria-hidden"); slide.removeAttribute("tabindex") }
      else { slide.setAttribute("aria-hidden", "true"); slide.setAttribute("tabindex", "-1") }
    })
    this.dotTargets.forEach((dot, i) => {
      const on = i === index
      dot.setAttribute("aria-current", on)
      dot.classList.toggle("bg-neutral-400", on)
      dot.classList.toggle("bg-neutral-700", !on)
      dot.classList.toggle("hover:bg-neutral-500", !on)
    })
  }
}
