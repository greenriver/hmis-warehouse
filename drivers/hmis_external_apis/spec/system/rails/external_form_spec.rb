###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

# Pins how a published external form behaves in a browser: external_forms.js and the inline scripts in the form
# partials. Runs in CI only (warehouse system tests). The page is the exact HTML PublishExternalFormsJob produces;
# see spec/support/external_form_browser_helper.rb for what is faked. Markup is covered by
# spec/models/hmis_external_apis/external_forms/form_rendering_spec.rb.
#
# Not covered here: GEOLOCATION, which needs map tiles and a faked browser location.
# See docs/features/hmis/hmis-external-forms.md
RSpec.feature 'External form in the browser', type: :rails_system, js: true do
  include_context 'RailsSystemHelper'
  include_context 'external form browser'

  let(:definition_json) { browser_definition }
  let(:form_definition) { create_external_form_definition(definition_json) }

  let(:pet_name_group) { dependent_group_containing('ext_spec_pet_name') }
  let(:shelter_name_group) { dependent_group_containing('ext_spec_shelter_name') }
  let(:why_no_pet_group) { dependent_group_containing('ext_spec_why_no_pet') }
  let(:last_pet_date_group) { dependent_group_containing('ext_spec_last_pet_date') }
  let(:pet_in_shelter_group) { dependent_group_containing('ext_spec_pet_in_shelter') }

  def dependent_group_containing(input_name)
    find(:xpath, %(//*[contains(concat(' ', @class, ' '), ' dependent-form-group ')][.//*[@name="#{input_name}"]]), visible: :all)
  end

  def expect_group_shown(group)
    expect(group).to match_css('.visible[aria-hidden="false"]', visible: :all)
    expect(group).to have_no_css('input:disabled, select:disabled, textarea:disabled', visible: :all)
  end

  def expect_group_hidden(group)
    expect(group).to match_css(':not(.visible)[aria-hidden="true"]', visible: :all)
    inputs = group.all('input, select, textarea', visible: :all, minimum: 1)
    expect(inputs.map(&:disabled?)).to all(be true)
  end

  def field_named(name)
    find(%([name="#{name}"]:not([type="hidden"])), match: :first, visible: :all)
  end

  # Fill every required field with a valid answer. Choosing "Yes" for the pet keeps the required
  # "Why no pet?" text and date blocks hidden.
  def fill_in_required_fields(except: [])
    fill_in 'First name', with: 'Spec' unless except.include?(:first_name)
    fill_in 'Phone (required)', with: '6175551234' unless except.include?(:phone)
    fill_in 'Email (required)', with: 'spec@example.com' unless except.include?(:email)
    fill_in 'Describe your situation', with: 'Some text' unless except.include?(:text)
    fill_in 'How many nights (required)', with: '3' unless except.include?(:integer)
    fill_in_date('Date of contact (required)', month: '3', day: '7', year: '2020') unless except.include?(:date)
    check 'I agree to the terms' unless except.include?(:boolean)
    choose 'Yes' unless except.include?(:radio)
    select 'Yes', from: 'Are you a veteran?' unless except.include?(:dropdown)
  end

  describe 'validation' do
    before { visit_external_form(form_definition) }

    {
      first_name: '[name="Client.firstName"]',
      text: '[name="ext_spec_text_required"]',
      dropdown: '[name="Client.veteranStatus"]',
      integer: '[name="ext_spec_integer_required"]',
      boolean: 'input[type="checkbox"][name="ext_spec_boolean_required"]',
    }.each do |field, selector|
      it "blocks submit when the required #{field} is empty" do
        fill_in_required_fields(except: [field])
        submit_external_form
        expect_submit_blocked_by(selector)
      end
    end

    it 'blocks submit when a required date is empty' do
      fill_in_required_fields(except: [:date])
      submit_external_form

      expect(date_part_inputs('Date of contact (required)')).to all(match_css('.is-invalid'))
      expect(page).to have_no_css('#confirmSubmitModal.show')
    end

    it 'marks every radio of an empty required radio group invalid' do
      fill_in_required_fields(except: [:radio])
      submit_external_form

      expect_submit_blocked_by('[name="ext_spec_radio"]')
      radios = all('input[type="radio"][name="ext_spec_radio"]')
      expect(radios.size).to eq(2)
      expect(radios).to all(match_css('.is-invalid'))
    end

    [
      { kind: 'email', label: 'Email (required)', value: 'not-an-email', input_name: 'ext_spec_email_required', message: 'Enter a valid email address' },
      { kind: 'number', label: 'How many nights (required)', value: 'abc', input_name: 'ext_spec_integer_required', message: 'Must be a number' },
    ].each do |example|
      it "shows the #{example[:kind]} message and blocks submit for a bad #{example[:kind]}" do
        fill_in_required_fields
        fill_in example[:label], with: example[:value]
        submit_external_form

        expect_submit_blocked_by(%([name="#{example[:input_name]}"]))
        expect(page).to have_css('.invalid-feedback', text: example[:message], visible: true)
      end
    end

    it 'does not block submit for a bad phone number (PHONE has no pattern)' do
      fill_in_required_fields
      fill_in 'Phone (required)', with: 'abc'
      fill_in 'Phone (optional)', with: 'abc'
      submit_external_form

      expect_submit_opened_confirm_modal
      expect(field_named('ext_spec_phone_required')).to match_css('.is-valid')
    end

    it 'shows the phone message for an empty required phone' do
      fill_in_required_fields(except: [:phone])
      submit_external_form

      expect_submit_blocked_by('[name="ext_spec_phone_required"]')
      expect(page).to have_css('.invalid-feedback', text: 'Enter a valid 10-digit phone number', visible: true)
    end

    it 'shows "Date is not valid" for an impossible date on focusout, and blocks submit' do
      fill_in_required_fields
      fill_in_date('Date of contact (required)', month: '2', day: '30', year: '2020')
      date_parts = date_part_inputs('Date of contact (required)')
      focus_out(date_parts.last)

      expect(page).to have_css('.text-danger.is-invalid', text: 'Date is not valid')

      submit_external_form

      # Each part is valid on its own; the message div keeps is-invalid, and the submit handler doesn't clear it
      expect(date_parts).to all(match_css('.is-valid'))
      expect_submit_blocked_by('.text-danger')
    end

    it 'does not block submit after an impossible date is entered in a block that is then hidden' do
      pending 'bug: hiding a block leaves is-invalid on the date message div, and the submit handler counts every .is-invalid'

      fill_in_required_fields(except: [:radio])
      choose 'No'
      fill_in 'Why no pet?', with: 'Allergies'
      fill_in_date('When did you last have a pet?', month: '2', day: '30', year: '2020')
      _month, _day, year = date_part_inputs('When did you last have a pet?')
      focus_out(year)
      expect(page).to have_css('.text-danger.is-invalid', text: 'Date is not valid')

      choose 'Yes'
      expect_group_hidden(last_pet_date_group)
      submit_external_form

      expect_submit_opened_confirm_modal
    end

    describe 'focusout' do
      it 'marks a field invalid, then valid, without submitting' do
        email = field_named('ext_spec_email_required')

        fill_in 'Email (required)', with: 'not-an-email'
        focus_out(email)
        expect(email).to match_css('.is-invalid')

        fill_in 'Email (required)', with: 'spec@example.com'
        focus_out(email)
        expect(email).to match_css('.is-valid')

        expect(page).to have_no_css('#confirmSubmitModal.show')
      end

      it 'marks an empty required field invalid' do
        first_name = field_named('Client.firstName')
        focus_out(first_name)
        expect(first_name).to match_css('.is-invalid')
      end

      it 'marks the whole radio group valid when a radio is chosen' do
        choose 'Yes'
        focus_out(find('input[type="radio"][name="ext_spec_radio"][value="yes"]'))

        radios = all('input[type="radio"][name="ext_spec_radio"]')
        expect(radios).to all(match_css('.is-valid'))
      end
    end

    # `required` on an INPUT_GROUP itself can't be published today (the definition schema rejects it; see
    # form_rendering_spec.rb). This covers a required checkbox inside a group.
    it 'blocks submit when a required INPUT_GROUP checkbox is unchecked' do
      pending 'bug: FormGenerator#render_form_group skips the needs-validation wrapper for INPUT_GROUP children'

      fill_in_required_fields
      submit_external_form

      expect_submit_blocked_by('input[type="checkbox"][name="ext_spec_document_ssn"]')
    end
  end

  describe 'conditional items' do
    before { visit_external_form(form_definition) }

    it 'hides each conditional block at load and disables its inputs' do
      [pet_name_group, shelter_name_group, why_no_pet_group, last_pet_date_group, pet_in_shelter_group].each do |group|
        expect_group_hidden(group)
      end
    end

    it 'shows a block when the radio matches, and hides it again when it stops matching' do
      choose 'Yes'
      expect_group_shown(pet_name_group)
      expect_group_hidden(why_no_pet_group)

      choose 'No'
      expect_group_hidden(pet_name_group)
      expect_group_shown(why_no_pet_group)
      expect_group_shown(last_pet_date_group)
    end

    it 'shows a block when the dropdown matches, and hides it again when it stops matching' do
      select 'Shelter', from: 'Where did you sleep last night?'
      expect_group_shown(shelter_name_group)

      select 'Street', from: 'Where did you sleep last night?'
      expect_group_hidden(shelter_name_group)
    end

    it 'does not let a required field in a hidden block block submit; once shown, it does' do
      fill_in_required_fields
      submit_external_form
      expect_submit_opened_confirm_modal
      within('#confirmSubmitModal') { click_button 'Check Entries' }
      expect(page).to have_no_css('#confirmSubmitModal.show')

      choose 'No'
      expect_group_shown(why_no_pet_group)
      submit_external_form

      expect_submit_blocked_by('[name="ext_spec_why_no_pet"]')
    end

    it 'shows the enable_behavior ALL item only when every condition matches' do
      pending 'bug: _dependent_group.haml never passes enable_behavior, so addDependentGroup defaults to ANY'

      choose 'Yes'
      expect(page).to have_select('Where did you sleep last night?', selected: 'Car')
      expect_group_hidden(pet_in_shelter_group)

      select 'Shelter', from: 'Where did you sleep last night?'
      expect_group_shown(pet_in_shelter_group)
    end
  end

  describe 'a block that depends on the initial_selected dropdown option' do
    let(:definition_json) do
      definition = browser_definition
      main_section_items(definition) << {
        'type' => 'STRING',
        'link_id' => 'shown_when_dropdown_car',
        'text' => 'Is the car yours?',
        'mapping' => { 'custom_field_key' => 'ext_spec_car_owner' },
        'enable_behavior' => 'ANY',
        'enable_when' => [
          { 'question' => 'dropdown_choice', 'operator' => 'EQUAL', 'answer_code' => 'car' },
        ],
      }
      definition
    end
    let(:car_owner_group) { dependent_group_containing('ext_spec_car_owner') }

    before { visit_external_form(form_definition) }

    it 'is shown at load because its condition matches' do
      pending 'bug: addDependentGroup hides every block at load without checking the current answers'

      expect(page).to have_select('Where did you sleep last night?', selected: 'Car')
      expect_group_shown(car_owner_group)
    end

    it 'hides when the dropdown changes away, and shows again when it changes back' do
      select 'Street', from: 'Where did you sleep last night?'
      expect_group_hidden(car_owner_group)

      select 'Car', from: 'Where did you sleep last night?'
      expect_group_shown(car_owner_group)
    end
  end

  describe 'payload' do
    before { visit_external_form(form_definition) }

    it 'uploads the answers under their input names' do
      fill_in_required_fields
      check 'Food'
      fill_in 'Nickname', with: 'Specky'
      fill_in "What is your pet's name?", with: 'Rex'
      submit_and_confirm_external_form

      expect(page).to have_css('#successModal.show', visible: true)
      payload = captured_payload

      expect(payload).to include(
        'Client.firstName' => 'Spec',
        'Client.veteranStatus' => 'YES',
        'ext_spec_string_optional' => 'Specky',
        'ext_spec_phone_required' => '6175551234',
        'ext_spec_email_required' => 'spec@example.com',
        'ext_spec_text_required' => 'Some text',
        'ext_spec_integer_required' => '3',
        'ext_spec_radio' => 'yes',
        'ext_spec_dropdown' => 'car',
        'ext_spec_pet_name' => 'Rex',
      )
    end

    it 'sends 1 for a checked box and 0 for an unchecked one, standalone and in a group' do
      fill_in_required_fields
      check 'Food'
      submit_and_confirm_external_form

      payload = captured_payload
      expect(payload).to include(
        'ext_spec_boolean_required' => '1',
        'ext_spec_service_food' => '1',
        'ext_spec_service_shelter' => '0',
        'ext_spec_document_id' => '0',
        'ext_spec_document_ssn' => '0',
      )
    end

    it 'sends a date as YYYY-MM-DD under the item name, and an empty optional date as an empty string' do
      fill_in_required_fields
      submit_and_confirm_external_form

      payload = captured_payload
      expect(payload['ext_spec_date_required']).to eq('2020-03-07')
      expect(payload['ext_spec_date_optional']).to eq('')
    end

    it 'includes form_definition_id, form_content_digest and the captcha score from the presign response' do
      publication = form_definition.external_form_publications.order(:id).last
      fill_in_required_fields
      submit_and_confirm_external_form

      payload = captured_payload
      expect(ProtectedId::Encoder.decode(payload['form_definition_id']).to_s).to eq(form_definition.id.to_s)
      expect(payload['form_content_digest']).to eq(publication.content_digest)
      expect(payload['captcha_score']).to eq(encrypted_captcha_score)
    end

    it 'leaves out answers in hidden blocks' do
      fill_in_required_fields(except: [:radio])
      choose 'No'
      fill_in 'Why no pet?', with: 'Allergies'
      choose 'Yes'
      expect_group_hidden(why_no_pet_group)
      submit_and_confirm_external_form

      payload = captured_payload
      expect(payload.keys).not_to include('ext_spec_why_no_pet', 'ext_spec_last_pet_date', 'ext_spec_shelter_name')
      expect(payload.keys).to include('ext_spec_pet_name', 'ext_spec_pet_in_shelter')
    end

    # The fakes answer any request, so pin the shape the real Lambda and S3 presigned URL accept: a wrong method or
    # Content-Type fails every upload in production, and form answers must never go in the presign query string.
    it 'requests a presigned URL with only the captcha token, then PUTs JSON to it' do
      fill_in_required_fields
      submit_and_confirm_external_form
      expect(page).to have_css('#successModal.show', visible: true)

      presign_request, upload_request = external_form_requests
      expect(external_form_requests.map { |request| request[:kind] }).to eq([:presign, :upload])

      presign_uri = URI.parse(presign_request[:url])
      expect(presign_request[:method]).to eq('GET')
      expect(presign_uri.path).to eq("#{external_form_stub_path}/presign")
      expect(Rack::Utils.parse_query(presign_uri.query)).to eq('captchaToken' => 'test-token')

      expect(upload_request[:method]).to eq('PUT')
      expect(URI.parse(upload_request[:url]).path).to eq("#{external_form_stub_path}/upload")
      expect(upload_request[:headers]['content-type']).to eq('application/json')
    end
  end

  # One scenario past the browser: the payload the page built goes through the same consumer that reads S3 in
  # production. Only the Lambda and the S3 bucket are fakes.
  describe 'round trip into the warehouse' do
    let!(:submissions_credential) do
      GrdaWarehouse::RemoteCredentials::S3.where(slug: 'hmis_external_form_submissions').first_or_create! do |record|
        record.bucket = 'external-forms'
        record.region = 'us-east-1'
        record.username = ''
        record.encrypted_password = ''
        record.active = true
      end
    end
    let(:s3_client_double) { double('S3Client') }
    let(:s3_object_double) { double('S3Object', key: 'external-form-spec-object', last_modified: 1.minute.ago) }

    before { visit_external_form(form_definition) }

    it 'stores a FormSubmission from the payload the browser built' do
      fill_in_required_fields
      fill_in 'Nickname', with: 'Specky'
      submit_and_confirm_external_form
      expect(page).to have_css('#successModal.show', visible: true)
      payload_json = captured_payload_json

      allow(s3_client_double).to receive(:count).and_return(1)
      allow(s3_client_double).to receive(:list_objects).and_return([s3_object_double])
      allow(s3_client_double).to receive(:get_as_io).with(key: 'external-form-spec-object').and_return(StringIO.new(payload_json))
      allow(s3_client_double).to receive(:delete).with(key: 'external-form-spec-object').and_return(true)
      allow_any_instance_of(GrdaWarehouse::RemoteCredentials::S3).to receive(:s3).and_return(s3_client_double)

      # Needs ENABLE_HMIS_API=true, which CI sets for the whole Rails Tests workflow
      expect(HmisExternalApis::ConsumeExternalFormSubmissionsJob).to be_enabled

      submission_scope = form_definition.external_form_submissions
      expect do
        HmisExternalApis::ConsumeExternalFormSubmissionsJob.new.perform
      end.to change(submission_scope, :count).by(1)

      submission = submission_scope.sole
      raw_data = JSON.parse(submission.raw_data.to_json)
      expect(submission.spam_score).to eq(external_form_captcha_score)
      expect(raw_data).to eq(JSON.parse(payload_json))
      expect(raw_data).to include(
        'Client.firstName' => 'Spec',
        'ext_spec_string_optional' => 'Specky',
      )
      expect(submission.form_values.keys).not_to include('captcha_score', 'form_definition_id', 'form_content_digest')
      expect(s3_client_double).to have_received(:delete).with(key: 'external-form-spec-object')
    end
  end

  describe 'household handling' do
    let(:definition_json) { browser_definition(household_definition) }
    let(:household_id_pattern) { /\AHH[0-9A-F]{26}\z/ }

    def expect_household_member_offer
      within('#successModal.show') do
        expect(page).to have_button('Add another household member', visible: true)
      end
    end

    def expect_no_household_member_offer
      within('#successModal.show') do
        expect(page).to have_button('Done')
        expect(page).to have_no_button('Add another household member')
      end
    end

    context 'without hh_id' do
      before { visit_external_form(form_definition) }

      it 'offers "Add another household member" after a Family submission' do
        fill_in_required_fields
        choose 'Family'
        submit_and_confirm_external_form

        expect_household_member_offer
      end

      it 'does not offer it after an Individual submission' do
        fill_in_required_fields
        choose 'Individual'
        submit_and_confirm_external_form

        expect_no_household_member_offer
      end

      it 'sends a new 28-character household ID with SELF_HEAD_OF_HOUSEHOLD' do
        expect(page).to have_no_css('#householdWarning', visible: true)
        fill_in_required_fields
        choose 'Family'
        submit_and_confirm_external_form

        payload = captured_payload
        expect(payload['Enrollment.householdId']).to match(household_id_pattern)
        expect(payload['Enrollment.relationshipToHoH']).to eq('SELF_HEAD_OF_HOUSEHOLD')
        expect(payload['ext_spec_individual_or_family']).to eq('Family')
      end

      it 'reopens the form with hh_id set to the first submission household ID' do
        fill_in_required_fields
        choose 'Family'
        submit_and_confirm_external_form
        household_id = captured_payload['Enrollment.householdId']

        within('#successModal.show') { click_button 'Add another household member' }

        expect(page).to have_current_path(/[?&]hh_id=#{household_id}\z/, url: true)
        expect(page).to have_css('#householdWarning', visible: true)
        expect(page).to have_checked_field('Family', disabled: true)
      end
    end

    context 'with a valid hh_id in the URL' do
      let(:household_id) { 'HH1234567890123ABCDEF0123456' }

      before { visit_external_form(form_definition, query: { hh_id: household_id }) }

      it 'checks and disables Family and shows the household warning' do
        expect(page).to have_checked_field('Family', disabled: true)
        expect(page).to have_field('Individual', disabled: true, checked: false)
        expect(page).to have_css('#householdWarning', visible: true, text: 'Family Survey In Progress')
      end

      it 'sends that household ID with DATA_NOT_COLLECTED' do
        fill_in_required_fields
        submit_and_confirm_external_form

        payload = captured_payload
        expect(payload['Enrollment.householdId']).to eq(household_id)
        expect(payload['Enrollment.relationshipToHoH']).to eq('DATA_NOT_COLLECTED')
      end

      it 'sends the Family household type' do
        pending 'bug: the checked Family radio is disabled, and disabled inputs are not serialized'

        fill_in_required_fields
        submit_and_confirm_external_form

        expect(captured_payload['ext_spec_individual_or_family']).to eq('Family')
      end

      it 'offers "Add another household member" after submitting' do
        fill_in_required_fields
        submit_and_confirm_external_form

        expect_household_member_offer
      end

      # On a shared device, keeping hh_id would file the next respondent into this household
      it 'drops hh_id when "Exit Family Survey" is clicked' do
        within('#householdWarning') { click_button 'Exit Family Survey' }

        expect_fresh_form_without_household
      end

      it 'drops hh_id when "Done" is clicked after submitting' do
        fill_in_required_fields
        submit_and_confirm_external_form

        within('#successModal.show') { click_button 'Done' }

        expect_fresh_form_without_household
      end

      # Comparing against a path with no query fails while hh_id is still in the URL
      def expect_fresh_form_without_household
        expect(page).to have_current_path(external_form_page_url_path)
        expect_external_form_booted
        expect(page).to have_no_css('#householdWarning', visible: true)
        expect(page).to have_field('Family', disabled: false, checked: false)
        expect(page).to have_field('Individual', disabled: false, checked: false)
      end
    end
  end

  describe 'success and error' do
    context 'when the upload succeeds' do
      before { visit_external_form(form_definition) }

      it 'hides the form and shows the success modal' do
        fill_in_required_fields
        submit_and_confirm_external_form

        expect(page).to have_css('#successModal.show', visible: true, text: 'Your response has been recorded.')
        expect(page).to have_no_css('form', visible: :all)
        expect(page).to have_no_css('main', visible: :all)
      end
    end

    context 'when the presign request fails' do
      let(:presign_response) { :error }

      before { visit_external_form(form_definition) }

      it 'shows the error modal and sends no upload' do
        fill_in_required_fields
        submit_and_confirm_external_form

        expect(page).to have_css('#errorModal.show', visible: true)
        expect(page).to have_css('form')
        expect(page).to have_no_css('#captured-payload', visible: :all)
      end
    end

    context 'when the upload fails' do
      let(:upload_response) { :error }

      before { visit_external_form(form_definition) }

      it 'shows the error modal and leaves the form in place' do
        fill_in_required_fields
        submit_and_confirm_external_form

        expect(page).to have_css('#errorModal.show', visible: true)
        expect(page).to have_css('form')
        expect(page).to have_field('First name', with: 'Spec')
        expect(page).to have_no_css('#successModal.show')
      end
    end
  end
end
