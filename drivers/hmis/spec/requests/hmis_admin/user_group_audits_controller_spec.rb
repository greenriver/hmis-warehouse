###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe HmisAdmin::UserGroupAuditsController, type: :request do
  let!(:data_source) { create(:hmis_data_source) }
  let!(:admin) { create(:acl_user) }

  before do
    create_access_control(Hmis::User.find(admin.id), [])
    sign_in admin
  end

  around { |example| PaperTrailHelper.with_paper_trail { example.run } }

  def exported_names(group)
    get export_hmis_admin_user_group_audit_path(group, format: :csv)
    CSV.parse(response.body, headers: true).map { |row| row['Entity Name'] }.uniq
  end

  ['=1+1', '+1', '-1', '@SUM(A1)', "\t=1"].each do |name|
    it "exports a group named #{name.inspect} as text" do
      expect(exported_names(create(:hmis_user_group, name: name))).to eq(["'#{name}"])
    end
  end

  it 'exports an ordinary group name unchanged' do
    expect(exported_names(create(:hmis_user_group, name: 'Shelter - Staff = A'))).to eq(['Shelter - Staff = A'])
  end
end
