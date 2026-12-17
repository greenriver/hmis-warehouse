###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# A public submission of an external form, consumed from S3 by ConsumeExternalFormSubmissionsJob.
# Marking it reviewed runs the form processor, which may create a Client and Enrollment.
# See docs/features/hmis/hmis-external-forms.md for more details.
module HmisExternalApis::ExternalForms
  class FormSubmission < ::HmisExternalApis::HmisExternalApisBase
    include ::Hmis::Hud::Concerns::FormSubmittable
    self.table_name = 'hmis_external_form_submissions'
    has_paper_trail

    belongs_to :definition, class_name: 'Hmis::Form::Definition'
    # Enrollment that was generated as a result of processing this form submission. Only applicable for certain external forms, like the PIT.
    belongs_to :enrollment, class_name: 'Hmis::Hud::Enrollment', optional: true
    has_one :client, through: :enrollment
    has_one :clh_location, through: :form_processor

    include HasPiiAttributes
    pii_attr :raw_data, as: :json, level: 1, required: true
    pii_attr :notes, as: :free_text

    validate :validate_status_change
    private def validate_status_change
      return unless status_changed? && status.present? && status_was.present?

      errors.add(:status, :invalid, full_message: 'Cannot change status from Reviewed to New') if status_was == 'reviewed' && status == 'new'
    end

    # The recaptcha spam score is a float between 0 (likely spam) and 1.0 (likely real)
    # For now we will start with 0.5 as the threshold, maybe we will adjust in future
    SPAM_THRESHOLD = 0.5
    scope :not_spam, -> { where(spam_score: SPAM_THRESHOLD...).or(where(spam_score: nil)) }
    scope :spam, -> { where(spam_score: ...SPAM_THRESHOLD) }

    # Submissions shown in the project's External Forms review queue: those for any version of a
    # form definition with an active instance on the project. Uses for_project instead of
    # for_project_through_entities because external forms are limited to project-level instances.
    scope :in_review_queue_for, ->(project) do
      instances = Hmis::Form::Instance.with_role(:EXTERNAL_FORM).for_project(project.id).active
      joins(:definition).where(
        definition: {
          identifier: instances.select(:definition_identifier),
          data_source_id: project.data_source_id,
        },
      )
    end

    def spam
      spam_score && spam_score < SPAM_THRESHOLD
    end

    # HMIS Project where this External FormSubmission is reviewed.
    # External Form definitions are only expected to have ONE active project, and
    # this will raise an error if that's not the case.
    # (It doesn't make sense for an external form to be 'managed' in multiple projects.)
    def parent_project
      definition.instances.active.for_projects.sole.entity
    end

    def self.apply_filters(input)
      Hmis::Filter::ExternalFormSubmissionFilter.new(input).filter_scope(self)
    end

    def self.from_raw_data(raw_data, object_key:, last_modified:, form_definition:, spam_score: nil)
      # there might be a submission already if we processed it but didn't delete it from s3
      submission = where(object_key: object_key).first_or_initialize
      submission.status ||= 'new'
      submission.spam_score ||= spam_score

      submission.attributes = {
        submitted_at: last_modified,
        definition_id: form_definition.id,
        raw_data: raw_data,
      }
      submission.save!
      submission
    end

    VALUE_FIELDS = [
      'float',
      'integer',
      'boolean',
      'string',
      'text',
      'date',
      'json',
    ].map { |v| [v, "value_#{v}"] }

    # keys that are added to raw_values upon submission, but are not part of the form values
    EXTRANEOUS_KEYS = ['captcha_score', 'form_definition_id', 'form_content_digest'].freeze

    def form_values
      raw_data.reject { |key, _| EXTRANEOUS_KEYS.include?(key) }
    end

    # Consider external form submissions to have "Project Entry" data collection stage, because they may generate new Enrollments. This method is used by the form processor to set DataCollectionStage on related records that are produced, such as Disability records.
    def data_collection_stage
      1
    end

    # Run a FormProcessor against the values, to build related records (such as CustomDataElements, Enrollment, etc). It does not save the related records.
    # Note: project is only needed if the form creates Enrollments. If the form only generates CDEs, it doesn't need a project. (it can retrieve the data source ID from current_user)
    def run_form_processor(current_user, project: nil)
      values_to_process = form_values.clone

      # Only if there are Client and/or Enrollment fields in the form definition, initialize an enrollment
      # (which will in turn initialize a Client, inside the form processor).
      if definition.updates_client_or_enrollment?
        raise 'Access denied' unless project

        household_id = form_values['Enrollment.householdId']
        relationship_to_hoh = form_values['Enrollment.relationshipToHoH']

        # household id doesn't match expected format
        hh_invalid_format = household_id && !(household_id.starts_with?('HH') && household_id.size > 20)
        # household id has a conflict in this data source in another project (just to be safe)
        hh_conflict = household_id && Hmis::Hud::Enrollment.where(household_id: household_id, data_source: project.data_source).where.not(project: project).exists?

        if hh_invalid_format || hh_conflict
          household_id = nil
          relationship_to_hoh = nil
        end

        # Relationship to HoH is expected to be enum format, eg 'SELF_HEAD_OF_HOUSEHOLD'. This translates it to integer value (SELF_HEAD_OF_HOUSEHOLD => 1), or nil if invalid
        relationship_to_hoh = Types::HmisSchema::Enums::Hud::RelationshipToHoH.values.excluding('INVALID')[relationship_to_hoh]&.value

        # if no household id, generate a new one
        household_id ||= Hmis::Hud::Enrollment.generate_household_id

        # set default relationship_to_hoh (1 for new household, 99 for existing household)
        relationship_to_hoh ||= project.enrollments.where(household_id: household_id).exists? ? 99 : 1

        # No need to process these fields further, so remove them
        values_to_process.delete('Enrollment.householdId')
        values_to_process.delete('Enrollment.relationshipToHoH')

        build_enrollment(
          enrollment_id: Hmis::Hud::Base.generate_uuid,
          project: project,
          data_source: project.data_source,
          entry_date: created_at,
          household_id: household_id,
          relationship_to_hoh: relationship_to_hoh,
          # user is provided by the form processor only when there are enrollment-related fields provided in form_values
          user: Hmis::Hud::User.from_user(current_user),
        )
      else
        # Without a client there is nothing to attach a location record to, so skip it. The review
        # screen still shows the submitted location, because it reads the value from raw_data.
        values_to_process.delete('Geolocation.coordinates')
      end

      form_processor = build_form_processor(definition: definition)

      form_processor.hud_values = values_to_process
      # We skip the form_processor.collect_form_validations step, because the external form has already been
      # submitted. If it's invalid, there is nothing the user can do about it now.
      # Also skip form_processor.collect_record_validations since e don't want to completely block from processing
      # if the external submission results in invalid values. We should process and allow correction after-the-fact.

      # Run to create CDEs, and client/enrollment if applicable
      form_processor.run!(user: current_user)
    end
  end
end
