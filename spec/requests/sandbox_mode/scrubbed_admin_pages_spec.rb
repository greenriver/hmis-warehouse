###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Pages that call integrations after SandboxMode::Scrubber', type: :request do
  let(:data_source) { create(:source_data_source) }
  let(:role) { create(:role, can_view_projects: true, can_edit_data_sources: true, can_manage_config: true) }
  let(:user) { create(:acl_user) }
  let(:collection) { create(:collection) }

  before do
    collection.set_viewables({ data_sources: [data_source.id] })
    setup_access_control(user, role, collection)
    sign_in user
  end

  it 'requires no training for a user who had a default course' do
    lms = Talentlms::Config.new(subdomain: 'partner', api_key: 'live').tap { |config| config.save!(validate: false) }
    course = Talentlms::Course.new(config: lms, courseid: 1, name: 'Required', default: true).tap { |c| c.save!(validate: false) }
    role.update!(training_required: true)
    expect(user.required_training_courses).to contain_exactly(course)

    SandboxMode::Scrubber.new.run!
    get root_path

    expect(response.location.to_s).not_to include(user_training_path)
  end

  it 'renders the HMIS import config edit page with its S3 error state for a scrubbed config' do
    GrdaWarehouse::HmisImportConfig.create!(
      data_source_id: data_source.id,
      active: true,
      s3_region: 'us-east-1',
      s3_bucket_name: 'live-bucket',
      s3_access_key_id: 'AKIAEXAMPLE',
      s3_secret_access_key: 'live-secret',
      s3_path: 'hmis/',
    )
    SandboxMode::Scrubber.new.run!

    get edit_data_source_hmis_import_config_path(data_source)

    expect(response).to have_http_status(:ok)
    expect(response.body).to include('Unable to connect to S3.')
  end

  it 'does not open the custom import edit page for a scrubbed config' do
    config = GrdaWarehouse::CustomImports::Config.create!(
      data_source: data_source,
      user: user,
      import_type: 'CustomImportsBostonService::ImportFile',
      description: 'Live Import',
      s3_bucket: 'live-bucket',
      s3_prefix: 'prefix/',
      s3_region: 'us-east-1',
      s3_access_key_id: 'AKIAEXAMPLE',
      s3_secret_access_key: 'live-secret',
      import_hour: 4,
      active: true,
    )
    SandboxMode::Scrubber.new.run!

    get edit_data_source_custom_import_path(data_source, config)

    expect(response).to have_http_status(:not_found)
  end
end
