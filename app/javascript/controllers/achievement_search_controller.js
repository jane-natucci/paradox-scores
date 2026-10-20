import { Controller } from "@hotwired/stimulus"
import { prepare, search } from "fuzzy_search"

// Press "f" anywhere (outside a text field) to open a search box over every
// achievement of the current game; arrow keys and Enter jump to the page.
// The list is fetched the first time it's needed and kept for the session.
let entries = null
let loading = null

function load() {
  loading ||= fetch("/achievements.json", { headers: { Accept: "application/json" } })
    .then((response) => (response.ok ? response.json() : Promise.reject(new Error(response.status))))
    .then((list) => { entries = list.map(prepare) })
    .catch(() => { loading = null })
  return loading
}

export default class extends Controller {
  static targets = ["panel", "input", "results", "status"]

  connect() {
    this.onKeydown = this.onKeydown.bind(this)
    document.addEventListener("keydown", this.onKeydown)
    this.hits = []
    this.selected = 0
  }

  disconnect() {
    document.removeEventListener("keydown", this.onKeydown)
  }

  onKeydown(event) {
    if (event.key !== "f" && event.key !== "F") return
    if (event.metaKey || event.ctrlKey || event.altKey || event.isComposing) return
    if (this.typingElsewhere(event.target) || this.isOpen) return

    event.preventDefault()
    this.open()
  }

  typingElsewhere(element) {
    return element && (element.isContentEditable || ["INPUT", "TEXTAREA", "SELECT"].includes(element.tagName))
  }

  get isOpen() {
    return !this.panelTarget.classList.contains("hidden")
  }

  open() {
    this.previousFocus = document.activeElement
    this.panelTarget.classList.remove("hidden")
    this.inputTarget.value = ""
    this.render([])
    this.statusTarget.textContent = entries ? "" : "Loading…"
    this.inputTarget.focus()
    load().then(() => {
      if (this.isOpen) {
        this.statusTarget.textContent = entries ? "" : "Couldn't load the achievements. Try again."
        this.update()
      }
    })
  }

  close() {
    this.panelTarget.classList.add("hidden")
    this.previousFocus?.focus?.()
  }

  closeOnBackdrop(event) {
    if (event.target === this.panelTarget) this.close()
  }

  update() {
    const query = this.inputTarget.value.trim()
    this.hits = entries && query ? search(query, entries) : []
    this.selected = 0
    this.render(this.hits)
    if (entries && query) this.statusTarget.textContent = this.hits.length ? "" : "No achievement matches that."
  }

  keydown(event) {
    if (event.key === "Escape") {
      event.preventDefault()
      this.close()
    } else if (event.key === "ArrowDown" || event.key === "ArrowUp") {
      event.preventDefault()
      if (this.hits.length === 0) return
      const step = event.key === "ArrowDown" ? 1 : -1
      this.selected = (this.selected + step + this.hits.length) % this.hits.length
      this.highlight()
    } else if (event.key === "Enter") {
      event.preventDefault()
      const hit = this.hits[this.selected]
      if (hit) window.location.assign(`/achievements/${hit.id}`)
    }
  }

  render(hits) {
    this.resultsTarget.replaceChildren(...hits.map((hit, index) => this.row(hit, index)))
    this.highlight()
  }

  row(hit, index) {
    const link = document.createElement("a")
    link.href = `/achievements/${hit.id}`
    link.setAttribute("role", "option")
    link.dataset.index = index
    link.className = "flex items-center gap-3 px-3 py-2 rounded-lg"
    link.addEventListener("mousemove", () => {
      if (this.selected !== index) {
        this.selected = index
        this.highlight()
      }
    })

    if (hit.icon_url) {
      const icon = document.createElement("img")
      icon.src = hit.icon_url
      icon.alt = ""
      icon.width = 32
      icon.height = 32
      icon.className = "w-8 h-8 rounded shrink-0"
      link.append(icon)
    }

    const text = document.createElement("span")
    text.className = "min-w-0 flex-1"
    const name = document.createElement("span")
    name.className = "block truncate text-sm text-neutral-100"
    name.textContent = hit.name
    const description = document.createElement("span")
    description.className = "block truncate text-xs text-neutral-500"
    description.textContent = hit.description || ""
    text.append(name, description)
    link.append(text)

    if (hit.tier) {
      const tier = document.createElement("span")
      tier.className = "text-xs uppercase shrink-0 text-neutral-500"
      tier.textContent = hit.tier
      link.append(tier)
    }
    return link
  }

  highlight() {
    Array.from(this.resultsTarget.children).forEach((row, index) => {
      const active = index === this.selected
      row.classList.toggle("bg-neutral-800", active)
      row.setAttribute("aria-selected", active ? "true" : "false")
      if (active) row.scrollIntoView({ block: "nearest" })
    })
  }
}
