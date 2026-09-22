import { Controller } from "@hotwired/stimulus"

// "Show more" for a list that's already fully server-rendered (just
// visually hidden past the initial cap) -- no page load, no pagination,
// see #20. Scoped to this.element so it only ever reveals rows inside
// its own list, not unrelated hidden elements elsewhere on the page.
export default class extends Controller {
  static targets = ["button"]

  show() {
    this.element.querySelectorAll(".hidden").forEach((row) => row.classList.remove("hidden"))
    this.buttonTarget.remove()
  }
}
