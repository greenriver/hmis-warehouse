import { Controller } from "@hotwired/stimulus"

// Asks for confirmation on form submit when the checkbox was toggled since page load.
export default class extends Controller {
  static get targets() {
    return ['input'];
  }
  static get values() {
    return {
      onMessage: String,
      offMessage: String
    };
  }

  connect() {
    this.initialChecked = this.inputTarget.checked;
    this.form = this.element.closest('form');
    this.onSubmit = this.confirmChange.bind(this);
    if (this.form) this.form.addEventListener('submit', this.onSubmit);
  }

  disconnect() {
    if (this.form) this.form.removeEventListener('submit', this.onSubmit);
  }

  confirmChange(event) {
    if (this.inputTarget.checked === this.initialChecked) return;

    const message = this.inputTarget.checked ? this.onMessageValue : this.offMessageValue;
    if (window.confirm(message)) return;

    event.preventDefault();
    // jquery_ujs disables the submit button from a document-level submit handler that ignores preventDefault.
    event.stopPropagation();
  }
}
