const LINK_TRIGGERS = "[data-loads-in-ajax-modal], [data-loads-in-pjax-modal]"
const FORM_TRIGGERS = "[data-submits-to-ajax-modal], [data-submits-to-pjax-modal]"
const CLOSE_TRIGGERS = "[data-ajax-modal-close], [data-pjax-modal-close], [pjax-modal-close]"

let instanceCount = 0

// Loads URLs and form responses into the shared Bootstrap modal frame. Uses window.$
// because csp_nonce_relay.js patches its .html() and Bootstrap's .modal() is on it.
export default class AjaxModal {
  constructor(modalElement) {
    this.modalElement = modalElement
    this.modal = window.$(modalElement)
    this.namespace = `.ajaxModal${++instanceCount}`
    this.initialPath = window.location.toString()
    this.initialContent = this.content().html()
    this.request = undefined

    this.listen()
  }

  title() {
    return this.modal.find("[data-ajax-modal-title]")
  }

  loading() {
    return this.modal.find("[data-ajax-modal-loading]")
  }

  content() {
    return this.modal.find("[data-ajax-modal-content]")
  }

  listen() {
    this._registerLinks()
    this._registerForms()
    this._registerClose()
    this._registerOnHide()
  }

  stopListening() {
    window.$("body").off(this.namespace)
    this.modal.off(this.namespace)
  }

  _registerLinks() {
    window.$("body").on(`click${this.namespace}`, LINK_TRIGGERS, (e) => {
      e.preventDefault()
      const href = e.currentTarget.getAttribute("href")
      window.history.replaceState({}, "Modal", href)
      this.loadUrl(href)
    })
  }

  loadUrl(url) {
    if (new window.URL(url, window.location.href).origin !== window.location.origin) return

    if (this.request) this.request.abort()
    this.content().html(this.initialContent)
    this.open()
    this.request = window.$.ajax({
      url,
      dataType: "html",
      headers: { "X-AJAX-MODAL": true },
      complete: (xhr, status) => {
        if (status === "abort") return
        this.content().html(xhr.responseText)
      },
    })
    return this.request
  }

  _registerForms() {
    window.$("body").on(`submit${this.namespace}`, FORM_TRIGGERS, (event) => {
      const form = event.currentTarget
      event.preventDefault()
      this.open()
      window.$.ajax({
        url: form.getAttribute("action"),
        type: form.getAttribute("method"),
        dataType: "html",
        data: window.$(form).serialize(),
        headers: { "X-AJAX-MODAL": true },
        complete: (xhr) => {
          this.loading().hide()
          this.content().html(xhr.responseText)
        },
      })
      return false
    })
  }

  _registerClose() {
    this.modal.on(`click${this.namespace}`, CLOSE_TRIGGERS, () => this.close())
  }

  _registerOnHide() {
    this.modal.on(`hidden.bs.modal${this.namespace}`, () => {
      if (this.request) this.request.abort()
      this.reset()
      window.history.replaceState({}, "Modal", this.initialPath)
    })
  }

  open() {
    this.modal.modal("show")
  }

  close() {
    this.reset()
    this.modal.modal("hide")
  }

  reset() {
    this.title().html("Loading")
    this.modal.find("[data-ajax-modal-body]").html("")
    this.modal.find("[data-ajax-modal-footer]").html("")
    this.loading().show()
  }

  closeAndReload() {
    if (this.initialPath) window.history.pushState({}, "Modal", this.initialPath)
    window.location.reload()
  }
}
