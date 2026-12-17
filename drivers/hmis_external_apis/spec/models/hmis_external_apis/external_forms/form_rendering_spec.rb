###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

# Pins how PublishExternalFormsJob renders a definition to static HTML. Browser behavior is covered by
# drivers/hmis_external_apis/spec/system/rails/external_form_spec.rb.
# See docs/features/hmis/hmis-external-forms.md
RSpec.describe 'External form rendering', type: :model do
  include_context 'external form publishing'

  let(:definition_json) { all_supported_items_definition }
  let(:form_definition) { create_external_form_definition(definition_json) }
  let(:publication) { publish_external_form(form_definition) }
  let(:doc) { Nokogiri::HTML5(publication.content) }
  let(:form) { doc.at_css('form') }

  before do
    set_external_form_config(presign_url: '/external_form_spec_stub/presign')
  end

  # The visible input for a name. Excludes the hidden inputs that carry DATE values and checkbox "0" values.
  def input_named(name)
    inputs = form.css(%([name="#{name}"])).reject { |node| node['type'] == 'hidden' }
    expect(inputs).to be_present, "expected an input named #{name}"
    inputs.first
  end

  def hidden_inputs_named(name)
    form.css(%(input[type="hidden"][name="#{name}"]))
  end

  def form_group_for(node)
    node.ancestors('.form-group').first
  end

  def fieldset_for(node)
    node.ancestors('fieldset').first
  end

  def label_for(input)
    form.at_css(%(label[for="#{input['id']}"]))
  end

  # A DATE renders month/day/year inputs with no name, plus one hidden input that carries the item's name
  def date_fieldset(name)
    hidden_input = hidden_inputs_named(name).first
    fieldset_for(hidden_input)
  end

  def date_parts(name)
    date_fieldset(name).css('input:not([type="hidden"])')
  end

  def classes_of(node)
    node['class'].to_s.split
  end

  def page_scripts
    doc.css('script:not([src])').map(&:text)
  end

  # [{ target_id:, conditions:, call: }] for each addDependentGroup call in the page scripts
  def dependent_group_calls
    pattern = /var conditions= (\[.*?\]);\s*var target = '#' \+ "([^"]+)";\s*(window\.addDependentGroup\([^)]*\));/m
    page_scripts.flat_map do |script|
      script.scan(pattern).map do |conditions_json, target_id, call|
        { target_id: target_id, conditions: JSON.parse(conditions_json), call: call }
      end
    end
  end

  # Matches hidden inputs too, so it works for a DATE, whose only named input is hidden
  def dependent_wrapper_for(name)
    node = form.at_css(%([name="#{name}"]))
    expect(node).to be_present, "expected an input named #{name}"
    node.ancestors('.dependent-form-group').first
  end

  describe 'page shell' do
    it 'has one novalidate form with a submit button, and the title as h1' do
      expect(doc.css('form').size).to eq(1)
      expect(form.key?('novalidate')).to be true
      expect(form.css('button[type="submit"]').map(&:text).map(&:strip)).to eq(['Submit form'])
      expect(doc.at_css('h1').text).to eq(form_definition.title)
    end

    it 'adds a hidden form_definition_id that decodes to the definition ID' do
      inputs = hidden_inputs_named('form_definition_id')
      expect(inputs.size).to eq(1)

      decoded_id = ProtectedId::Encoder.decode(inputs.first['value'])
      expect(decoded_id.to_s).to eq(form_definition.id.to_s)
    end

    it 'adds a hidden form_content_digest that matches the publication' do
      inputs = hidden_inputs_named('form_content_digest')
      expect(inputs.size).to eq(1)
      expect(inputs.first['value']).to eq(publication.content_digest)
    end

    # The test env doesn't annotate views with filenames as development does, so DISPLAY text supplies the comment
    context 'when the rendered page contains an HTML comment' do
      let(:definition_json) do
        definition = all_supported_items_definition
        main_section_items(definition) << {
          'type' => 'DISPLAY',
          'link_id' => 'display_with_comment',
          'text' => 'Visible text<!-- internal note -->',
        }
        definition
      end

      it 'strips it from the published page' do
        expect(form.at_xpath('.//div[normalize-space(text())="Visible text"]')).to be_present
        expect(doc.xpath('//comment()')).to be_empty
        expect(publication.content).not_to include('internal note')
      end
    end

    context 'when optional config is not set' do
      it 'loads no reCAPTCHA or Sentry script and has no CSP meta tag' do
        script_srcs = doc.css('script[src]').map { |node| node['src'] }
        expect(script_srcs).to all(satisfy { |src| !src.include?('recaptcha') && !src.include?('sentry') })
        expect(doc.at_css('meta[http-equiv="Content-Security-Policy"]')).to be_nil
      end
    end

    context 'when reCAPTCHA, Sentry and CSP config are set' do
      before do
        set_external_form_config(
          recaptcha_key: 'spec-recaptcha-key',
          sentry_sdk_url: 'https://js.sentry-cdn.com/spec-key.min.js',
          csp_content: "default-src 'self'",
        )
      end

      it 'loads both scripts and adds the CSP meta tag' do
        script_srcs = doc.css('script[src]').map { |node| node['src'] }
        expect(script_srcs).to include('https://www.google.com/recaptcha/api.js?render=spec-recaptcha-key')
        expect(script_srcs).to include('https://js.sentry-cdn.com/spec-key.min.js')

        csp_meta = doc.at_css('meta[http-equiv="Content-Security-Policy"]')
        expect(csp_meta['content']).to eq("default-src 'self'")
      end

      it 'passes the reCAPTCHA key and presign URL to the page script' do
        app_config_script = page_scripts.find { |script| script.include?('window.appConfig') }
        app_config_json = app_config_script[/window\.appConfig = (\{.*?\});/, 1]
        expect(JSON.parse(app_config_json)).to eq(
          'recaptchaKey' => 'spec-recaptcha-key',
          'presignUrl' => '/external_form_spec_stub/presign',
        )
      end
    end

    it 'renders the household warning hidden' do
      warning = doc.at_css('#householdWarning')
      expect(warning['style']).to eq('display:none;')
    end

    it 'loads Leaflet when the form has a GEOLOCATION item' do
      expect(doc.css('script[src*="leaflet"]').size).to eq(1)
      expect(doc.css('link[href*="leaflet"]').size).to eq(1)
    end

    context 'without a GEOLOCATION item' do
      let(:definition_json) { without_item(all_supported_items_definition, 'geolocation') }

      it 'does not load Leaflet' do
        expect(doc.css('script[src*="leaflet"]')).to be_empty
        expect(doc.css('link[href*="leaflet"]')).to be_empty
      end
    end
  end

  describe 'item types' do
    it 'renders plain STRING as a text input with its helper text' do
      input = input_named('Client.firstName')
      group = form_group_for(input)

      expect(input['type']).to eq('text')
      expect(input['inputmode']).to eq('text')
      expect(input.key?('pattern')).to be false
      expect(group.at_css('label').text).to eq('First name')
      expect(group.at_css('.form-text.text-muted').text).to eq('Your legal first name')
      expect(group.at_css('.invalid-feedback').text).to eq('This is required')
    end

    it 'renders PHONE as a tel input with no pattern' do
      ['ext_spec_phone_required', 'ext_spec_phone_optional'].each do |name|
        input = input_named(name)
        expect(input['type']).to eq('tel')
        expect(input.key?('pattern')).to be(false), "#{name} should have no pattern"
        expect(form_group_for(input).at_css('.invalid-feedback').text).to eq('Enter a valid 10-digit phone number')
      end
    end

    it 'renders EMAIL as an email input' do
      ['ext_spec_email_required', 'ext_spec_email_optional'].each do |name|
        input = input_named(name)
        expect(input['type']).to eq('email')
        expect(form_group_for(input).at_css('.invalid-feedback').text).to eq('Enter a valid email address')
      end
    end

    it 'renders INTEGER as a numeric text input with a digits pattern' do
      ['ext_spec_integer_required', 'ext_spec_integer_optional'].each do |name|
        input = input_named(name)
        expect(input['type']).to eq('text')
        expect(input['inputmode']).to eq('numeric')
        expect(input['pattern']).to eq('\d*')
        expect(form_group_for(input).at_css('.invalid-feedback').text).to eq('Must be a number')
      end
    end

    it 'renders TEXT as a textarea' do
      required_input = input_named('ext_spec_text_required')
      optional_input = input_named('ext_spec_text_optional')

      expect(required_input.name).to eq('textarea')
      expect(optional_input.name).to eq('textarea')
    end

    it 'renders a required TEXT message as invalid feedback, and shows helper_text' do
      required_group = form_group_for(input_named('ext_spec_text_required'))
      optional_group = form_group_for(input_named('ext_spec_text_optional'))

      expect(required_group.at_css('.invalid-feedback').text).to eq('This is required')
      expect(required_group.css('.form-text').map(&:text)).not_to include('This is required')
      expect(optional_group.at_css('.form-text.text-muted').text).to eq('Optional notes')
    end

    it 'renders DATE as a fieldset with month, day and year inputs and one hidden input carrying the name' do
      expect(hidden_inputs_named('ext_spec_date_required').size).to eq(1)

      fieldset = date_fieldset('ext_spec_date_required')
      expect(fieldset.at_css('legend').text).to eq('Date of contact (required)')

      part_inputs = date_parts('ext_spec_date_required')
      expect(part_inputs.map { |node| node['placeholder'] }).to eq(['MM', 'DD', 'YYYY'])
      expect(part_inputs.map { |node| node['name'] }).to all(eq(''))
      expect(part_inputs.map { |node| node['inputmode'] }).to all(eq('numeric'))
      expect(part_inputs.map { |node| node['pattern'] }).to eq(['0?[1-9]|1[0-2]', '0?[1-9]|1[0-9]|2[0-9]|3[01]', '(19|20)\d{2}'])
      expect(fieldset.css('.text-danger.hide').size).to eq(1)
    end

    it 'renders BOOLEAN as a hidden "0" input plus a "1" checkbox with the same name' do
      hidden = hidden_inputs_named('ext_spec_boolean_required')
      checkbox = input_named('ext_spec_boolean_required')

      expect(hidden.size).to eq(1)
      expect(hidden.first['value']).to eq('0')
      expect(checkbox['type']).to eq('checkbox')
      expect(checkbox['value']).to eq('1')
      expect(form_group_for(checkbox).at_css('label.form-check-label').text).to eq('I agree to the terms')
    end

    it 'renders a DROPDOWN with a blank option, its options, the initial_selected option, and helper text' do
      select = input_named('ext_spec_dropdown')
      options = select.css('option')

      expect(options.map { |node| [node['value'], node.text] }).to eq(
        [
          ['', '-- Select'],
          ['street', 'Street'],
          ['car', 'Car'],
          ['shelter', 'Shelter'],
        ],
      )
      expect(select.css('option[selected]').map { |node| node['value'] }).to eq(['car'])
      expect(form_group_for(select).at_css('.form-text.text-muted').text).to eq('Pick the closest match')
    end

    it 'renders RADIO_BUTTONS with one radio per option and feedback after the last one' do
      radios = form.css('input[type="radio"][name="ext_spec_radio"]')
      expect(radios.map { |node| node['value'] }).to eq(['yes', 'no'])

      labels = radios.map { |radio| label_for(radio).text }
      expect(labels).to eq(['Yes', 'No'])

      feedback = form_group_for(radios.first).css('.invalid-feedback')
      expect(feedback.size).to eq(1)
      expect(feedback.first.parent).to eq(radios.last.parent)
      expect(feedback.first.text).to eq('This is required')
    end

    it 'renders a HUD pick_list_reference with the "(1) " prefix stripped from labels' do
      options = input_named('Client.veteranStatus').css('option')
      labels_by_value = options.to_h { |node| [node['value'], node.text] }

      expect(labels_by_value).to include(
        'NO' => 'No',
        'YES' => 'Yes',
        'CLIENT_DOESN_T_KNOW' => "Client doesn't know",
        'DATA_NOT_COLLECTED' => 'Data not collected',
      )
      expect(options.map(&:text)).to all(satisfy { |label| !label.match?(/\A\(\w+\) /) })
    end

    it 'renders each DISPLAY alert component with its alert class' do
      alerts = form.css('.alert').to_h { |node| [node.text, classes_of(node)] }

      expect(alerts).to eq(
        'Info alert with bold text' => ['alert', 'alert-info'],
        'Warning alert' => ['alert', 'alert-warning'],
        'Error alert' => ['alert', 'alert-danger'],
        'Success alert' => ['alert', 'alert-success'],
      )
    end

    it 'renders DISPLAY without a component as a plain div in a .form-group' do
      display = form.at_xpath('.//div[normalize-space(text())="Plain display text"]')

      expect(display).to be_present
      expect(display.key?('class')).to be false
      expect(classes_of(display.parent)).to eq(['form-group'])
    end

    it 'renders DISPLAY text unescaped' do
      info = form.at_css('.alert-info')
      expect(info.at_css('strong').text).to eq('bold')
    end

    it 'renders GEOLOCATION as a hidden input and a Get location button' do
      input = form.at_css('input[name="Geolocation.coordinates"]')
      group = form_group_for(input)

      expect(input.key?('hidden')).to be true
      expect(input.key?('required')).to be true
      expect(group.css('button').map { |node| node.text.strip }).to include('Get location')
      expect(group.at_css('label.required').text).to eq('Your location')
    end
  end

  describe 'required' do
    let(:required_names) do
      [
        'Client.firstName',
        'ext_spec_phone_required',
        'ext_spec_email_required',
        'ext_spec_text_required',
        'ext_spec_integer_required',
        'ext_spec_boolean_required',
        'ext_spec_radio',
        'Client.veteranStatus',
      ]
    end

    let(:optional_names) do
      [
        'ext_spec_string_optional',
        'ext_spec_phone_optional',
        'ext_spec_email_optional',
        'ext_spec_text_optional',
        'ext_spec_integer_optional',
        'ext_spec_dropdown',
      ]
    end

    it 'gives required items the required attribute and a .form-group.needs-validation wrapper' do
      required_names.each do |name|
        input = input_named(name)
        expect(input.key?('required')).to be(true), "#{name} should be required"
        expect(classes_of(form_group_for(input))).to include('form-group', 'needs-validation')
      end
    end

    it 'gives every radio of a required radio group the required attribute' do
      radios = form.css('input[type="radio"][name="ext_spec_radio"]')
      expect(radios.map { |node| node.key?('required') }).to all(be true)
    end

    it 'gives required inputs, textareas and selects a required label' do
      labelled_names = [
        'Client.firstName',
        'ext_spec_phone_required',
        'ext_spec_email_required',
        'ext_spec_text_required',
        'ext_spec_integer_required',
        'Client.veteranStatus',
      ]
      labelled_names.each do |name|
        label = label_for(input_named(name))
        expect(classes_of(label)).to include('required')
      end
    end

    it 'gives radio and date legends the required class' do
      radio_legend = form_group_for(input_named('ext_spec_radio')).at_css('legend')
      date_legend = date_fieldset('ext_spec_date_required').at_css('legend')

      expect(classes_of(radio_legend)).to eq(['required'])
      expect(classes_of(date_legend)).to eq(['required'])
    end

    it 'makes each part of a required DATE required' do
      parts = date_parts('ext_spec_date_required')
      expect(parts.map { |node| node.key?('required') }).to all(be true)
    end

    it 'gives a DATE needs-validation even when optional' do
      fieldset = date_fieldset('ext_spec_date_optional')
      expect(classes_of(form_group_for(fieldset))).to include('needs-validation')
      expect(classes_of(fieldset.at_css('legend'))).not_to include('required')

      parts = date_parts('ext_spec_date_optional')
      expect(parts.map { |node| node.key?('required') }).to all(be false)
    end

    it 'gives optional items none of these' do
      optional_names.each do |name|
        input = input_named(name)

        expect(input.key?('required')).to be(false), "#{name} should not be required"
        expect(classes_of(form_group_for(input))).not_to include('needs-validation')
        expect(classes_of(label_for(input))).not_to include('required')
      end
    end
  end

  describe 'groups' do
    let(:services_fieldset) { fieldset_for(input_named('ext_spec_service_food')) }

    it 'renders a section GROUP as <section> with an h2' do
      sections = form.css('section')
      expect(sections.size).to eq(1)
      expect(sections.first.at_css('> h2').text).to eq('Main section')
    end

    it 'renders an INPUT_GROUP as a fieldset with a legend inside a .form-group' do
      expect(services_fieldset.at_css('> legend').text).to eq('Which services do you want?')
      expect(services_fieldset.parent.name).to eq('div')
      expect(classes_of(services_fieldset.parent)).to eq(['form-group'])
    end

    it "does not wrap an INPUT_GROUP's children in their own .form-group" do
      expect(services_fieldset.css('.form-group')).to be_empty
      expect(services_fieldset.css('input[type="checkbox"]').map { |node| node['name'] }).to eq(['ext_spec_service_food', 'ext_spec_service_shelter'])
      expect(services_fieldset.css('input[type="hidden"]').map { |node| [node['name'], node['value']] }).to eq(
        [
          ['ext_spec_service_food', '0'],
          ['ext_spec_service_shelter', '0'],
        ],
      )
    end

    it 'gives an INPUT_GROUP legend no class' do
      legend = services_fieldset.at_css('> legend')
      expect(legend.key?('class')).to be false
    end

    it 'gives a required INPUT_GROUP checkbox the required attribute' do
      required_checkbox = input_named('ext_spec_document_ssn')
      optional_checkbox = input_named('ext_spec_document_id')

      expect(required_checkbox.key?('required')).to be true
      expect(optional_checkbox.key?('required')).to be false
    end

    it 'wraps a required INPUT_GROUP checkbox in needs-validation' do
      required_checkbox = input_named('ext_spec_document_ssn')
      documents_group = form_group_for(required_checkbox)

      expect(required_checkbox.ancestors('.needs-validation')).to be_present
      expect(classes_of(documents_group)).to include('needs-validation')
      expect(classes_of(form_group_for(services_fieldset))).not_to include('needs-validation')
    end

    it 'gives an optional INPUT_GROUP no data attribute or feedback' do
      expect(services_fieldset.key?('data-required-checkbox-group')).to be false
      expect(services_fieldset.css('.required-checkbox-group-feedback')).to be_empty
    end

    # The documents group also has a required SSN checkbox, so this also covers a required group with a required
    # BOOLEAN child.
    context 'with required: true on an INPUT_GROUP' do
      let(:definition_json) do
        definition = all_supported_items_definition
        group = main_section_items(definition).find { |item| item['link_id'] == 'checkbox_group_documents' }
        group['required'] = true
        definition
      end
      let(:documents_fieldset) { fieldset_for(input_named('ext_spec_document_ssn')) }

      it 'renders a required INPUT_GROUP with a data attribute, a required legend and the feedback message' do
        feedback_wrapper = documents_fieldset.at_css('> .required-checkbox-group-feedback')
        feedback = feedback_wrapper.at_css('> .invalid-feedback')

        expect(documents_fieldset.key?('data-required-checkbox-group')).to be true
        expect(classes_of(documents_fieldset.at_css('> legend'))).to eq(['required'])
        expect(feedback.text).to eq('Please select at least one')
        expect(documents_fieldset.element_children.last).to eq(feedback_wrapper)
      end

      it 'wraps a required INPUT_GROUP in .form-group.needs-validation' do
        expect(classes_of(form_group_for(documents_fieldset))).to include('form-group', 'needs-validation')
      end
    end
  end

  describe 'conditional items' do
    it 'wraps each item with enable_behavior in a .dependent-form-group' do
      wrappers = form.css('.dependent-form-group')
      expect(wrappers.size).to eq(5)
      expect(wrappers.map { |node| classes_of(node) }).to all(eq(['dependent-form-group', 'fade-effect']))
    end

    it 'calls addDependentGroup with the wrapper ID, the referenced input name and the answer_code' do
      calls_by_target = dependent_group_calls.to_h { |call| [call[:target_id], call[:conditions]] }

      expect(calls_by_target).to eq(
        dependent_wrapper_for('ext_spec_pet_name')['id'] => [{ 'input_name' => 'ext_spec_radio', 'input_value' => 'yes' }],
        dependent_wrapper_for('ext_spec_shelter_name')['id'] => [{ 'input_name' => 'ext_spec_dropdown', 'input_value' => 'shelter' }],
        dependent_wrapper_for('ext_spec_why_no_pet')['id'] => [{ 'input_name' => 'ext_spec_radio', 'input_value' => 'no' }],
        dependent_wrapper_for('ext_spec_last_pet_date')['id'] => [{ 'input_name' => 'ext_spec_radio', 'input_value' => 'no' }],
        dependent_wrapper_for('ext_spec_pet_in_shelter')['id'] => [
          { 'input_name' => 'ext_spec_radio', 'input_value' => 'yes' },
          { 'input_name' => 'ext_spec_dropdown', 'input_value' => 'shelter' },
        ],
      )
    end

    it 'passes enable_behavior to addDependentGroup' do
      all_target_id = dependent_wrapper_for('ext_spec_pet_in_shelter')['id']
      calls_by_behavior = dependent_group_calls.group_by do |call|
        call[:target_id] == all_target_id ? :all : :any
      end

      expect(calls_by_behavior[:all].map { |call| call[:call] }).to eq(['window.addDependentGroup(conditions, target, "ALL")'])
      expect(calls_by_behavior[:any].map { |call| call[:call] }).to all(eq('window.addDependentGroup(conditions, target, "ANY")'))
      expect(calls_by_behavior[:any].size).to eq(4)
    end
  end

  describe 'household handling' do
    def household_listener_targets
      pattern = /var target = '\[name="' \+ (".*?") \+ '"\]';\s*window\.addHouseholdTypeListener\(target\);/
      page_scripts.flat_map { |script| script.scan(pattern).flatten.map { |json| JSON.parse(json) } }
    end

    context 'with an individual_or_family item' do
      let(:definition_json) { household_definition }

      it 'calls addHouseholdTypeListener with that input name' do
        expect(household_listener_targets).to eq(['ext_spec_individual_or_family'])
      end
    end

    context 'without an individual_or_family item' do
      it 'does not call addHouseholdTypeListener' do
        expect(household_listener_targets).to be_empty
      end
    end
  end

  # The page is public and collects PII, so definition text must not become markup. DISPLAY text is the exception
  # (see 'renders DISPLAY text unescaped').
  describe 'escaping' do
    let(:payload) { '<script>window.injectedByDefinition = 1</script><b>bold</b>' }

    def with_payload(prefix)
      "#{prefix} #{payload}"
    end

    let(:definition_json) do
      {
        'name' => 'Escaping test form',
        'item' => [
          {
            'type' => 'GROUP',
            'link_id' => 'escape_section',
            'text' => with_payload('Section'),
            'item' => [
              {
                'type' => 'STRING',
                'link_id' => 'escape_string',
                'text' => with_payload('Label'),
                'helper_text' => with_payload('Help'),
                'mapping' => { 'custom_field_key' => 'ext_spec_escape_string' },
              },
              {
                'type' => 'CHOICE',
                'component' => 'DROPDOWN',
                'link_id' => 'escape_dropdown',
                'text' => 'Dropdown',
                'mapping' => { 'custom_field_key' => 'ext_spec_escape_dropdown' },
                'pick_list_options' => [{ 'code' => 'one', 'label' => with_payload('Option') }],
              },
              {
                'type' => 'CHOICE',
                'component' => 'RADIO_BUTTONS',
                'link_id' => 'escape_radio',
                'text' => with_payload('Radio'),
                'mapping' => { 'custom_field_key' => 'ext_spec_escape_radio' },
                'pick_list_options' => [{ 'code' => 'one', 'label' => with_payload('Radio option') }],
              },
              {
                'type' => 'GROUP',
                'component' => 'INPUT_GROUP',
                'link_id' => 'escape_input_group',
                'text' => with_payload('Group'),
                'item' => [
                  {
                    'type' => 'BOOLEAN',
                    'component' => 'CHECKBOX',
                    'link_id' => 'escape_checkbox',
                    'text' => with_payload('Checkbox'),
                    'mapping' => { 'custom_field_key' => 'ext_spec_escape_checkbox' },
                  },
                ],
              },
            ],
          },
        ],
      }
    end

    let(:form_definition) { create_external_form_definition(definition_json, title: with_payload('Title')) }

    it 'adds no script or markup from definition text' do
      injected_scripts = doc.css('script').select { |node| node.text.include?('injectedByDefinition') }

      expect(injected_scripts).to be_empty
      expect(doc.css('b')).to be_empty
    end

    it 'shows the text, tags included, as literal text' do
      string_input = input_named('ext_spec_escape_string')
      string_group = form_group_for(string_input)
      radio_group = form_group_for(input_named('ext_spec_escape_radio'))
      checkbox = input_named('ext_spec_escape_checkbox')

      expect(doc.at_css('h1').text).to eq(with_payload('Title'))
      expect(form.at_css('section > h2').text).to eq(with_payload('Section'))
      expect(label_for(string_input).text).to eq(with_payload('Label'))
      expect(string_group.at_css('.form-text.text-muted').text).to eq(with_payload('Help'))
      expect(input_named('ext_spec_escape_dropdown').css('option').map(&:text)).to eq(['-- Select', with_payload('Option')])
      expect(radio_group.at_css('legend').text).to eq(with_payload('Radio'))
      expect(radio_group.at_css('label.form-check-label').text).to eq(with_payload('Radio option'))
      expect(fieldset_for(checkbox).at_css('> legend').text).to eq(with_payload('Group'))
      expect(label_for(checkbox).text).to eq(with_payload('Checkbox'))
    end
  end

  describe 'publish errors' do
    # Each case records which guard fires: DefinitionValidator (in PublishExternalFormsJob#validate_form!),
    # FormGenerator, or the form view.
    let(:radio_item) do
      {
        'type' => 'CHOICE',
        'component' => 'RADIO_BUTTONS',
        'link_id' => 'radio',
        'text' => 'Radio',
        'mapping' => { 'custom_field_key' => 'radio' },
        'pick_list_options' => [{ 'code' => 'yes' }, { 'code' => 'no' }],
      }
    end

    def string_item(link_id, **attrs)
      {
        'type' => 'STRING',
        'link_id' => link_id,
        'text' => link_id.humanize,
        'mapping' => { 'custom_field_key' => link_id },
      }.merge(attrs.deep_stringify_keys)
    end

    def string_item_enabled_when(condition)
      string_item(
        'dependent',
        enable_behavior: 'ANY',
        enable_when: [{ question: 'radio' }.merge(condition)],
      )
    end

    def publish_items(*items)
      definition = create_external_form_definition(definition_with_items(*items))
      publish_external_form(definition)
    end

    it 'raises on an unsupported item type (FormGenerator)' do
      currency_item = {
        'type' => 'CURRENCY',
        'link_id' => 'amount',
        'text' => 'Amount',
        'mapping' => { 'custom_field_key' => 'amount' },
      }
      expect { publish_items(currency_item) }.to raise_error(/node type CURRENCY not supported/)
    end

    it 'raises on an unsupported CHOICE component (FormGenerator)' do
      checkbox_choice = radio_item.merge('component' => 'CHECKBOX')
      expect { publish_items(checkbox_choice) }.to raise_error(/component CHECKBOX not supported/)
    end

    it 'raises on a CHOICE with no options (DefinitionValidator schema check)' do
      no_options = radio_item.except('pick_list_options')
      expect { publish_items(no_options) }.to raise_error(/cannot publish form with errors: Schema error on item 'radio'/)
    end

    it 'raises on a CHOICE with an empty options list (DefinitionValidator schema check)' do
      empty_options = radio_item.merge('pick_list_options' => [])
      expect { publish_items(empty_options) }.to raise_error(/cannot publish form with errors: Schema error on item 'radio'/)
    end

    it 'raises on an unknown pick_list_reference (DefinitionValidator)' do
      bad_reference = radio_item.except('pick_list_options').merge('pick_list_reference' => 'NotARealPickList')
      expect { publish_items(bad_reference) }.to raise_error(/cannot publish form with errors: Invalid pick list for Link ID radio: NotARealPickList/)
    end

    it 'raises on a valid pick_list_reference that is not an enum (FormGenerator)' do
      server_pick_list = radio_item.except('pick_list_options').merge('pick_list_reference' => 'ENROLLABLE_PROJECTS')
      expect { publish_items(server_pick_list) }.to raise_error(/Unable to resolve pick list reference: ENROLLABLE_PROJECTS/)
    end

    it 'raises on an enable_when operator other than EQUAL (FormGenerator)' do
      dependent = string_item_enabled_when(operator: 'NOT_EQUAL', answer_code: 'yes')
      expect { publish_items(radio_item, dependent) }.to raise_error(/only supports enable_when with 'EQUAL' operator/)
    end

    it 'raises on an enable_when without answer_code (FormGenerator)' do
      dependent = string_item_enabled_when(operator: 'EQUAL', answer_codes: ['yes'])
      expect { publish_items(radio_item, dependent) }.to raise_error(/only supports enable_when with 'question' and 'answer_code'/)
    end

    it 'raises on an enable_when referencing a question with no mapping (FormGenerator)' do
      unmapped_radio = radio_item.except('mapping')
      dependent = string_item_enabled_when(operator: 'EQUAL', answer_code: 'yes')
      expect { publish_items(unmapped_radio, dependent) }.to raise_error(/missing node name for dependency with link_id#radio/)
    end

    it 'publishes a required INPUT_GROUP with a TEXT child' do
      input_group = {
        'type' => 'GROUP',
        'component' => 'INPUT_GROUP',
        'link_id' => 'contact_group',
        'text' => 'How can we contact you?',
        'required' => true,
        'item' => [
          {
            'type' => 'BOOLEAN',
            'link_id' => 'contact_phone',
            'text' => 'By phone call',
            'mapping' => { 'custom_field_key' => 'contact_phone' },
          },
          {
            'type' => 'TEXT',
            'link_id' => 'contact_other',
            'text' => 'Other, please specify',
            'mapping' => { 'custom_field_key' => 'contact_other' },
          },
        ],
      }
      published_doc = Nokogiri::HTML5(publish_items(input_group).content)
      fieldset = published_doc.at_css('fieldset[data-required-checkbox-group]')
      child_classes = fieldset.element_children.map { |node| [node.name, classes_of(node)] }
      textarea_index = child_classes.index { |name, _classes| name == 'textarea' }
      feedback_index = child_classes.index { |_name, classes| classes.include?('required-checkbox-group-feedback') }

      expect(fieldset.at_css('textarea[name="contact_other"]')).to be_present
      expect(textarea_index).to be < feedback_index
    end

    it 'raises on a required INPUT_GROUP with no BOOLEAN items (FormGenerator)' do
      input_group = {
        'type' => 'GROUP',
        'component' => 'INPUT_GROUP',
        'link_id' => 'text_only_group',
        'text' => 'Text only group',
        'required' => true,
        'item' => [string_item('group_text')],
      }
      expect { publish_items(input_group) }.to raise_error(/required INPUT_GROUP has no BOOLEAN items/)
    end

    it 'raises on required: true on a GROUP that is not an INPUT_GROUP (DefinitionValidator schema check)' do
      [{ 'component' => 'HORIZONTAL_GROUP' }, {}].each do |component_attrs|
        group = {
          'type' => 'GROUP',
          'link_id' => 'required_group',
          'text' => 'Required group',
          'required' => true,
          'item' => [
            {
              'type' => 'BOOLEAN',
              'link_id' => 'group_checkbox',
              'text' => 'Checkbox',
              'mapping' => { 'custom_field_key' => 'group_checkbox' },
            },
          ],
        }.merge(component_attrs)

        # The validator humanizes the link_id in its message
        expect { publish_items(group) }.to raise_error(
          /cannot publish form with errors: Schema error on item 'required group': property '\/item\/0\/item\/0\/required' is invalid/,
        )
      end
    end

    it 'raises on an individual_or_family item without a Family option (form view)' do
      household_item = radio_item.merge(
        'link_id' => 'individual_or_family',
        'pick_list_options' => [{ 'code' => 'Individual' }, { 'code' => 'Group' }],
      )
      expect { publish_items(household_item) }.to raise_error(/individual_or_family item doesnt match expectation/)
    end
  end
end
