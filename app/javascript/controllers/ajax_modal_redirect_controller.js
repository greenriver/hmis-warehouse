import { Controller } from "@hotwired/stimulus"

// Rendered by redirect_via_js inside the modal content. Navigates the page to a
// same-origin http(s) URL; anything else closes the modal.
export default class extends Controller {
  static values = { url: String }

  connect() {
    const content = window.ajaxModalInstance?.modalElement?.querySelector("[data-ajax-modal-content]")
    if (!content || !content.contains(this.element)) return

    let target
    try {
      target = new window.URL(this.urlValue, window.location.href)
    } catch {
      target = undefined
    }

    const allowed = target && ["http:", "https:"].includes(target.protocol) && target.origin === window.location.origin
    if (allowed) {
      window.location.href = target.href
    } else {
      console.warn("Refused modal redirect", this.urlValue)
      window.ajaxModalInstance?.close()
    }
  }
}
