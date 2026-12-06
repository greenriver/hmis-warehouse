import { Controller } from "@hotwired/stimulus"

// Rendered by redirect_via_js inside the modal content. Navigates the page to a
// same-origin http(s) URL; anything else closes the modal.
export default class extends Controller {
  static values = { url: String }

  connect() {
    if (!this.element.closest("#ajax-modal [data-ajax-modal-content]")) return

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
