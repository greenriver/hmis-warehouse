###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# Browser harness for published external forms (type: :rails_system, js: true; runs in CI only).
#
# In production the page is served from S3, the presign GET goes to a Lambda, and the upload PUT goes to an S3
# presigned URL. This harness replaces each of those and leaves the page's HTML and JS unchanged:
#
# - The page is published with PublishExternalFormsJob and served as a static file from the Capybara server.
# - The presign and upload requests go to a same-origin path with no route, and Ferrum request interception
#   answers them, so they never reach Rails.
# - The upload body is a Blob, which Chrome leaves out of intercepted requests, so the page's XMLHttpRequest#send
#   is wrapped to copy it into <pre id="captured-payload">.
# - reCAPTCHA is stubbed in the page.
#
# Usage:
#   include_context 'external form browser'
#   let(:form_definition) { create_external_form_definition(browser_definition) }
#   before { visit_external_form(form_definition) }
#
# See docs/features/hmis/hmis-external-forms.md
RSpec.shared_context 'external form browser' do
  include_context 'external form publishing'

  # rails_system specs get Capybara::DSL but not Capybara's RSpec matchers. have_css and friends work there only
  # through RSpec's have_* predicate fallback, which doesn't cover match_css.
  include Capybara::RSpecMatchers

  let(:external_form_stub_path) { '/external_form_spec_stub' }
  let(:external_form_captcha_score) { 0.9 }

  # How the fake Lambda and S3 answer: :ok or :error
  let(:presign_response) { :ok }
  let(:upload_response) { :ok }

  let!(:external_forms_encryption_key) do
    GrdaWarehouse::RemoteCredentials::SymmetricEncryptionKey.where(slug: 'hmis_external_forms_shared_key').first_or_create! do |record|
      record.algorithm = 'aes-256-cbc'
      record.key_hex = OpenSSL::Random.random_bytes(32).unpack1('H*')
      record.active = true
    end
  end

  # Encrypted the way the Lambda does, so ConsumeExternalFormSubmissionsJob can decrypt it
  let(:encrypted_captcha_score) { encrypt_like_lambda(external_forms_encryption_key, external_form_captcha_score) }

  let(:external_form_page_dir) { Rails.public_path.join('system', 'external_form_specs') }
  let(:external_form_page_path) { external_form_page_dir.join("#{SecureRandom.hex}.html") }

  before do
    set_external_form_config(presign_url: "#{external_form_stub_path}/presign")
  end

  after do |example|
    take_screenshot_for_debugging("external_form_#{example.metadata[:scoped_id].tr(':', '_')}") if example.exception
    FileUtils.rm_f(external_form_page_path)
  end

  # The test definition, minus GEOLOCATION so Leaflet isn't loaded from unpkg
  def browser_definition(definition = all_supported_items_definition)
    without_item(definition, 'geolocation')
  end

  def encrypt_like_lambda(credential, plain_text)
    cipher = OpenSSL::Cipher.new('aes-256-cbc')
    cipher.encrypt
    cipher.key = [credential.key_hex].pack('H*')
    iv = cipher.random_iv
    encrypted = cipher.update(plain_text.to_s) + cipher.final
    iv.unpack1('H*') + encrypted.unpack1('H*')
  end

  # Publish the definition, serve the exact HTML that would go to S3, stub the network, and wait for the page JS
  def visit_external_form(form_definition, query: nil)
    publication = publish_external_form(form_definition)
    FileUtils.mkdir_p(external_form_page_dir)
    File.write(external_form_page_path, publication.content)

    stub_external_form_network

    url = external_form_page_url_path
    url += "?#{query.to_query}" if query.present?
    visit url

    install_external_form_page_stubs
    expect_external_form_booted
    publication
  end

  # Path the published page is served at, without a query string
  def external_form_page_url_path
    "/system/external_form_specs/#{external_form_page_path.basename}"
  end

  # Answer the presign GET and upload PUT. Ferrum's intercept takes one pattern, and replaces any earlier one,
  # so keep it narrow: CDN script loads must not be paused.
  #
  # The fakes answer whatever arrives, so each request is recorded for specs to check the shape the real Lambda
  # and S3 presigned URL require (see external_form_requests).
  def stub_external_form_network
    browser = page.driver.browser
    browser.network.intercept(pattern: "*#{external_form_stub_path}*")
    browser.on(:request) do |request|
      if request.url.include?("#{external_form_stub_path}/presign")
        record_external_form_request(:presign, request)
        respond_to_presign(request)
      elsif request.url.include?("#{external_form_stub_path}/upload")
        record_external_form_request(:upload, request)
        respond_to_upload(request)
      else
        request.abort
      end
    end
  end

  # Presign and upload requests the page sent, in order. Each is a Hash with :kind (:presign or :upload),
  # :method, :url and :headers (header names downcased).
  def external_form_requests
    @external_form_requests ||= []
  end

  def record_external_form_request(kind, request)
    headers = request.headers.to_h.transform_keys(&:downcase)
    external_form_requests << {
      kind: kind,
      method: request.method,
      url: request.url,
      headers: headers,
    }
  end

  def respond_to_presign(request)
    return request.respond(responseCode: 500, body: '') if presign_response == :error

    body = {
      presignedUrl: "#{external_form_stub_path}/upload",
      captchaScore: encrypted_captcha_score,
    }.to_json
    request.respond(body: body, responseHeaders: { 'Content-Type' => 'application/json' })
  end

  def respond_to_upload(request)
    return request.respond(responseCode: 500, body: '') if upload_response == :error

    request.respond(body: '')
  end

  def install_external_form_page_stubs
    # Without this, grecaptcha.ready throws outside the page's try, and the spinner modal stays open
    execute_script(<<~JS)
      window.grecaptcha = {
        ready: function(fn) { fn(); },
        execute: function() { return Promise.resolve('test-token'); }
      };
    JS

    # Copy each Blob upload body into the DOM. Append to <body>, not <main>: handleSuccess removes <main>.
    execute_script(<<~JS)
      (function() {
        var originalSend = XMLHttpRequest.prototype.send;
        XMLHttpRequest.prototype.send = function(body) {
          if (body instanceof Blob) {
            body.text().then(function(text) {
              var pre = document.getElementById('captured-payload');
              if (!pre) {
                pre = document.createElement('pre');
                pre.id = 'captured-payload';
                document.body.appendChild(pre);
              }
              pre.textContent = text;
            });
          }
          return originalSend.apply(this, arguments);
        };
      })();
    JS
  end

  # Cuprite runs with js_errors: false, so a CDN or script failure would otherwise only show up as later timeouts.
  # external_forms.js only defines addDependentGroup if jQuery loaded (its first statement calls $), and modal comes
  # from Bootstrap. This works for any definition, with or without conditional items.
  def expect_external_form_booted
    booted_js = <<~JS
      typeof window.jQuery === 'function' &&
        typeof window.jQuery.fn.modal === 'function' &&
        typeof window.addDependentGroup === 'function'
    JS

    page.document.synchronize do
      next if evaluate_script(booted_js)

      raise Capybara::ExpectationNotMet,
            'External form page JS did not run. jQuery or Bootstrap probably failed to load from the CDN ' \
            '(jsdelivr, code.jquery.com), or external_forms.js threw.'
    end
  end

  # The JSON string the page uploaded, exactly as the browser built it. Capybara's text(:all) collapses whitespace,
  # so read textContent once the node exists.
  def captured_payload_json
    find('#captured-payload', visible: :all)
    evaluate_script("document.getElementById('captured-payload').textContent")
  end

  # The JSON the page uploaded, as a Hash
  def captured_payload
    JSON.parse(captured_payload_json)
  end

  def submit_external_form
    click_button 'Submit form'
  end

  # Submit, confirm, and wait for the success or error modal
  def submit_and_confirm_external_form
    submit_external_form
    expect_submit_opened_confirm_modal
    within('#confirmSubmitModal') { click_button 'Submit Form' }
  end

  def expect_submit_opened_confirm_modal
    expect(page).to have_css('#confirmSubmitModal.show', visible: true)
  end

  # The submit handler marks fields and decides whether to open the modal in one synchronous pass, so once the
  # invalid field is marked, the modal decision has already been made.
  def expect_submit_blocked_by(selector)
    expect(page).to have_css("#{selector}.is-invalid", visible: :all)
    expect(page).to have_no_css('#confirmSubmitModal.show')
  end

  def fill_in_date(legend, month:, day:, year:)
    fieldset = find(:fieldset, legend)
    fieldset.fill_in 'Month', with: month
    fieldset.fill_in 'Day', with: day
    fieldset.fill_in 'Year', with: year
  end

  # [month, day, year] inputs of a DATE item, found even when hidden or disabled
  def date_part_inputs(legend)
    fieldset = find(:fieldset, legend, visible: :all)
    ['Month', 'Day', 'Year'].map do |label|
      fieldset.find_field(label, disabled: :all, visible: :all)
    end
  end

  # Trigger the jQuery focusout handlers. jQuery 3.7 builds focusout from a capturing blur listener on the document
  # and never listens for native focusout, so dispatch blur. Cuprite's fill_in also dispatches blur, so filling a
  # field runs these handlers too.
  def focus_out(element)
    element.trigger('blur')
  end
end
