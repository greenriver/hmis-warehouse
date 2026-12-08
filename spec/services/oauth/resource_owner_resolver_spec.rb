###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Oauth::ResourceOwnerResolver do
  let(:impersonator_role) { create(:role, name: 'impersonator', can_impersonate_users: true, can_edit_users: true) }
  let(:true_user) { create(:user, superset_roles: ['Report Creator']).tap { |u| u.legacy_roles << impersonator_role } }
  let(:target) { create(:user, superset_roles: ['Report Creator']) }

  def resolve(id, user: true_user)
    described_class.call(true_user: user, impersonated_user_id: id)
  end

  it 'returns the impersonated user when the true user can impersonate' do
    expect(resolve(target.id)).to eq(target)
  end

  it 'accepts the id as a string' do
    expect(resolve(target.id.to_s)).to eq(target)
  end

  it 'returns the true user when the target has an effective superset role the true user lacks' do
    target.update!(superset_roles: ['Report Creator', 'Warehouse Admin'])
    expect(resolve(target.id)).to eq(true_user)
  end

  it 'returns the true user when the target is a Green River email with empty roles and the true user is a non-Green River email holding Green River Admin' do
    true_user.update_column(:email, 'admin@example.org')
    true_user.update!(superset_roles: ['Report Runner', 'Report Creator', 'Green River Admin'])
    target.update!(superset_roles: [])
    target.update_column(:email, 'target@greenriver.org')
    expect(resolve(target.id)).to eq(true_user)
  end

  it 'returns the true user when the target is in SUPERSET_PRIVILEGED_EMAILS with empty roles and the true user is not' do
    stub_const('ENV', ENV.to_h.except('SUPERSET_PRIVILEGED_DOMAINS').merge('SUPERSET_PRIVILEGED_EMAILS' => 'target@example.org'))
    true_user.update_column(:email, 'admin@example.org')
    true_user.update!(superset_roles: ['Report Runner', 'Report Creator'])
    target.update!(superset_roles: [])
    target.update_column(:email, 'target@example.org')
    expect(resolve(target.id)).to eq(true_user)
  end

  it 'returns the true user when a Green River target\'s roles are all unknown to Superset and match the true user\'s' do
    true_user.update_column(:email, 'admin@greenriver.org')
    true_user.update!(superset_roles: ['Mystery Role'])
    target.update_column(:email, 'target@greenriver.org')
    target.update!(superset_roles: ['Mystery Role'])
    expect(resolve(target.id)).to eq(true_user)
  end

  it 'returns the target when its effective roles are a subset of the true user\'s' do
    true_user.update!(superset_roles: ['Report Creator', 'Warehouse Admin'])
    expect(resolve(target.id)).to eq(target)
  end

  it 'returns the true user when no impersonation is set' do
    expect(resolve(nil)).to eq(true_user)
  end

  it 'returns the true user when they lack can_impersonate_users' do
    role = create(:role, name: 'editor only', can_impersonate_users: false, can_edit_users: true)
    editor = create(:user, superset_roles: ['Report Creator']).tap { |u| u.legacy_roles << role }
    expect(resolve(target.id, user: editor)).to eq(editor)
  end

  it 'returns the true user when they have can_impersonate_users but not can_edit_users' do
    role = create(:role, name: 'impersonate only', can_impersonate_users: true, can_edit_users: false)
    impersonator = create(:user, superset_roles: ['Report Creator']).tap { |u| u.legacy_roles << role }
    expect(resolve(target.id, user: impersonator)).to eq(impersonator)
  end

  it 'returns the true user when the impersonated user is deleted' do
    missing_id = target.id
    target.destroy!
    expect(resolve(missing_id)).to eq(true_user)
  end

  it 'returns a deactivated impersonated user' do
    target.update!(active: false)
    expect(resolve(target.id)).to eq(target)
  end
end
