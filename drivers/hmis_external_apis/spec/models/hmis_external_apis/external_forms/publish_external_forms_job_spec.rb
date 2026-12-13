###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'HmisExternalApis::PublishExternalFormsJob', type: :model do
  let!(:data_source) { create :hmis_data_source }
  let(:json_definition) do
    <<~JSON
      {
        "name": "Test form",
        "item": [
          {
            "type": "GROUP",
            "link_id": "group_1",
            "text": "Test group",
            "item": [
              {
                "link_id": "your_name",
                "mapping": {"custom_field_key": "your_name"},
                "required": true,
                "type": "STRING",
                "text": "Your Name"
              },
              {
                "link_id": "display_1",
                "type": "DISPLAY",
                "text": "Some informational content here",
                "enable_behavior": "ALL",
                "enable_when": [
                  {
                    "question": "your_name",
                    "operator": "EQUAL",
                    "answer_code": "robot"
                  }
                ]
              },
              {
                "link_id": "a_radio_choice",
                "mapping": {"custom_field_key": "a_radio_choice"},
                "required": true,
                "type": "CHOICE",
                "component": "RADIO_BUTTONS",
                "text": "Are you testing a form?",
                "pick_list_options": [
                  {
                    "code": "yes",
                    "label": "Yes"
                  },
                  {
                    "code": "no",
                    "label": "No"
                  }
                ]
              },
              {
                "link_id": "a_select_choice",
                "mapping": {"custom_field_key": "a_select_choice"},
                "type": "CHOICE",
                "component": "DROPDOWN",
                "text": "How many tests?",
                "pick_list_options": [
                  {
                    "code": "not_many",
                    "label": "Not many"
                  },
                  {
                    "code": "a_whole_bunch",
                    "label": "A whole bunch"
                  }
                ]
              },
              {
                "link_id": "a_checkbox",
                "mapping": {"custom_field_key": "a_checkbox"},
                "type": "BOOLEAN",
                "component": "CHECKBOX",
                "text": "I understand that this is a test"
              }
            ]
          }
        ]
      }
    JSON
  end

  let(:form_definition) do
    create(:hmis_external_form_definition, definition: JSON.parse(json_definition), data_source: data_source)
  end

  before(:each) do
    {
      site_logo_alt: 'test site alt',
      site_logo_url: 'logo.png',
      site_logo_width: 100,
      site_logo_height: 100,
      recaptcha_key: 'fakekey',
      presign_url: 'http://example.com',
      sentry_sdk_url: 'https://js.sentry-cdn.com/your-key.js',
    }.each do |key, value|
      AppConfigProperty.create!(key: "external_forms/#{key}", value: value)
    end
  end

  # Rendered content is pinned in form_rendering_spec.rb
  it 'saves a publication of valid HTML under the definition object key' do
    publication_scope = form_definition.external_form_publications
    expect do
      HmisExternalApis::PublishExternalFormsJob.new.perform(form_definition.id)
    end.to change(publication_scope, :count).by(1)

    publication = publication_scope.order(:id).last

    expect(Nokogiri::HTML5(publication.content).errors).to be_empty
    expect(publication.object_key).to eq(form_definition.external_form_object_key)
    expect(publication.content_definition).to eq(form_definition.definition)
  end

  # The job uploads to a public-read bucket, so each guard must stop the publish before anything is rendered or saved
  describe 'publish guards' do
    def publish(definition)
      HmisExternalApis::PublishExternalFormsJob.new.perform(definition.id)
    end

    def external_form_definition(**attrs)
      create(:hmis_external_form_definition, definition: JSON.parse(json_definition), data_source: data_source, **attrs)
    end

    [Hmis::Form::Definition::DRAFT, Hmis::Form::Definition::RETIRED].each do |status|
      it "does not publish a #{status} definition" do
        definition = external_form_definition(status: status)

        expect { publish(definition) }.to raise_error(ActiveRecord::RecordNotFound)
        expect(definition.external_form_publications).to be_empty
      end
    end

    # A definition with another role can't hold an external_form_object_key, so without the role filter this
    # would fail later, on the object key check, with a RuntimeError instead
    it 'does not publish a definition whose role is not EXTERNAL_FORM' do
      definition = create(:hmis_form_definition, definition: JSON.parse(json_definition), data_source: data_source)

      expect { publish(definition) }.to raise_error(ActiveRecord::RecordNotFound)
      expect(definition.external_form_publications).to be_empty
    end

    it 'does not publish a definition without an external_form_object_key' do
      definition = external_form_definition(external_form_object_key: nil)

      expect { publish(definition) }.to raise_error(RuntimeError, 'form must have external_form_object_key')
      expect(definition.external_form_publications).to be_empty
    end

    context 'in production with the external forms setup incomplete' do
      before do
        # No public_bucket, submissions bucket or shared key credential exists in this spec
        allow(Rails.env).to receive(:production?).and_return(true)
      end

      it 'raises MissingConfigError naming what is missing, and saves nothing' do
        definition = external_form_definition

        expect { publish(definition) }.to raise_error(
          HmisExternalApis::PublishExternalFormsJob::MissingConfigError,
          /external forms feature is not properly configured: .*slug=public_bucket/,
        )
        expect(definition.external_form_publications).to be_empty
      end
    end
  end
end
