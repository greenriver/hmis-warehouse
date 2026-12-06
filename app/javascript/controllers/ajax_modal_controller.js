import { Controller } from "@hotwired/stimulus"
import AjaxModal from "../lib/ajax_modal"

// Owns the shared #ajax-modal frame and publishes it as window.ajaxModalInstance
// for the chart controllers and other callers.
export default class extends Controller {
  connect() {
    if (this.element.parentElement?.closest("#ajax-modal")) return

    const existing = window.ajaxModalInstance
    if (existing && existing.modalElement !== this.element && existing.modalElement.isConnected) return

    this.modal = new AjaxModal(this.element)
    window.ajaxModalInstance = this.modal
  }

  disconnect() {
    if (!this.modal) return

    this.modal.stopListening()
    if (window.ajaxModalInstance === this.modal) window.ajaxModalInstance = undefined
    this.modal = undefined
  }
}
