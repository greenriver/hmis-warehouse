###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Admin::UserGroupAuditsController, type: :request do
  include AccessControlSetup

  let(:admin) { create(:acl_user) }

  before do
    setup_access_control(admin, create(:role, can_audit_users: true), create(:collection))
    sign_in admin
  end

  around { |example| PaperTrailHelper.with_paper_trail { example.run } }

  def exported_names(group)
    get export_admin_user_group_audit_path(group, format: :csv)
    CSV.parse(response.body, headers: true).map { |row| row['Entity Name'] }.uniq
  end

  ['=1+1', '+1', '-1', '@SUM(A1)', "\t=1", "\n=1", "\r=1", '＝1', '＋1', '－1', '＠A1'].each do |name|
    it "exports a group named #{name.inspect} as text" do
      expect(exported_names(create(:user_group, name: name))).to eq(["'#{name}"])
    end
  end

  it 'exports an editor whose name starts with a formula character as text' do
    editor = create(:user, first_name: '=1+1', last_name: 'Editor')
    group = PaperTrail.request(whodunnit: editor.id.to_s) { create(:user_group, name: 'Shelter Staff') }

    get export_admin_user_group_audit_path(group, format: :csv)

    expect(CSV.parse(response.body, headers: true).map { |row| row['Editor'] }.uniq).to eq(["'=1+1 Editor"])
  end

  it 'exports an ordinary group name unchanged' do
    expect(exported_names(create(:user_group, name: 'Shelter - Staff = A'))).to eq(['Shelter - Staff = A'])
  end
end
