import { Controller } from "@hotwired/stimulus"

// Same show/hide timing as achievements.jane.berlin's wall-popup controller --
// a short show delay avoids flashing tooltips while the mouse just passes
// over several tiles, and a longer hide grace period keeps the tooltip
// up briefly after the mouse leaves (e.g. to reach the wiki link inside
// it) instead of vanishing the instant the cursor drifts off the icon.
const SHOW_DELAY_MS = 120
const HIDE_GRACE_MS = 500

export default class extends Controller {
  static targets = ["popup"]

  show() {
    clearTimeout(this.hideTimeout)
    clearTimeout(this.showTimeout)
    this.showTimeout = setTimeout(() => {
      this.reveal()
    }, SHOW_DELAY_MS)
  }

  hide() {
    clearTimeout(this.showTimeout)
    clearTimeout(this.hideTimeout)
    this.hideTimeout = setTimeout(() => {
      this.popupTarget.classList.remove("achievement-tooltip--visible")
      this.popupTarget.style.removeProperty("--tooltip-shift")
    }, HIDE_GRACE_MS)
  }

  // Tooltips are centered on their tile by default, which clips off-screen
  // for tiles near the left/right edge of a dense grid -- nudge back into
  // view with a CSS variable rather than fighting the centering transform.
  reveal() {
    this.popupTarget.classList.add("achievement-tooltip--visible")
    this.popupTarget.style.removeProperty("--tooltip-shift")

    const rect = this.popupTarget.getBoundingClientRect()
    const margin = 8
    let shift = 0
    if (rect.left < margin) {
      shift = margin - rect.left
    } else if (rect.right > window.innerWidth - margin) {
      shift = window.innerWidth - margin - rect.right
    }

    if (shift !== 0) {
      this.popupTarget.style.setProperty("--tooltip-shift", `${shift}px`)
    }
  }
}
