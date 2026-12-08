###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Superset do
  let(:api) { instance_double(Superset::Api) }

  before do
    allow(Superset::Api).to receive(:new).and_return(api)
  end

  describe '.superset_base_url' do
    it 'splices "superset" into the FQDN when SUPERSET_FQDN is unset' do
      allow(ENV).to receive(:fetch).and_call_original
      allow(ENV).to receive(:fetch).with('FQDN', anything).and_return('warehouse.example.org')
      allow(ENV).to receive(:fetch).with('SUPERSET_FQDN', anything) { |_key, default| default }

      expect(described_class.superset_base_url).to eq('https://warehouse.superset.example.org')
    end

    it 'uses SUPERSET_FQDN verbatim when set' do
      allow(ENV).to receive(:fetch).and_call_original
      allow(ENV).to receive(:fetch).with('SUPERSET_FQDN', anything).and_return('dashboards.example.org')

      expect(described_class.superset_base_url).to eq('https://dashboards.example.org')
    end
  end

  describe '.warehouse_login_url' do
    before { allow(described_class).to receive(:superset_base_url).and_return('https://superset.example.test') }

    it 'points at the URL-encoded warehouse login provider path', :devise_only do
      expect(described_class.warehouse_login_url).to eq('https://superset.example.test/login/The%20Warehouse')
    end

    it 'returns the bare base URL when no user is given', :jwt_only do
      expect(described_class.warehouse_login_url).to eq('https://superset.example.test')
    end

    it 'returns the bare base URL when the user has no last_connector_id', :jwt_only do
      user = instance_double(User, last_connector_id: nil)

      expect(described_class.warehouse_login_url(user)).to eq('https://superset.example.test')
    end

    it "routes through Superset's own oauth2-proxy sign-in endpoint with the user's connector_id, so Dex skips its connector picker", :jwt_only do
      user = instance_double(User, last_connector_id: 'keycloak')

      expect(described_class.warehouse_login_url(user)).
        to eq('https://superset.example.test/oauth2/sign_in?connector_id=keycloak&rd=%2F')
    end
  end

  describe '.available?' do
    context 'under AuthMethod.jwt?' do
      before { allow(AuthMethod).to receive(:jwt?).and_return(true) }

      it 'is unavailable when SUPERSET_ADMIN_PASS is unset' do
        allow(ENV).to receive(:[]).and_call_original
        allow(ENV).to receive(:[]).with('SUPERSET_ADMIN_PASS').and_return(nil)

        expect(described_class.available?).to eq(false)
      end

      it 'is available in development as soon as a password is set, even the insecure default' do
        allow(Rails.env).to receive(:development?).and_return(true)
        allow(ENV).to receive(:[]).and_call_original
        allow(ENV).to receive(:[]).with('SUPERSET_ADMIN_PASS').and_return('admin')

        expect(described_class.available?).to eq(true)
      end

      it 'is unavailable outside development when the password is still the insecure default' do
        allow(Rails.env).to receive(:development?).and_return(false)
        allow(ENV).to receive(:[]).and_call_original
        allow(ENV).to receive(:[]).with('SUPERSET_ADMIN_PASS').and_return('admin')

        expect(described_class.available?).to eq(false)
      end

      it 'is available outside development when a non-default password is set' do
        allow(Rails.env).to receive(:development?).and_return(false)
        allow(ENV).to receive(:[]).and_call_original
        allow(ENV).to receive(:[]).with('SUPERSET_ADMIN_PASS').and_return('a-real-password')

        expect(described_class.available?).to eq(true)
      end
    end

    # The Devise branch of .available? queries Doorkeeper::Application, a constant in the :devise
    # Gemfile group that the jwt arm never loads.
    context 'under AuthMethod.devise?', :devise_only do
      before { allow(AuthMethod).to receive(:jwt?).and_return(false) }

      it 'is available when a Doorkeeper::Application is registered for the Superset host' do
        Doorkeeper::Application.create!(
          name: 'Superset',
          redirect_uri: "#{described_class.superset_base_url}/oauth/authorize",
        )

        expect(described_class.available?).to eq(true)
      end

      it 'is unavailable when the only registered Doorkeeper::Application points elsewhere' do
        Doorkeeper::Application.create!(
          name: 'Unrelated',
          redirect_uri: 'https://unrelated.example.test/oauth/authorize',
        )

        expect(described_class.available?).to eq(false)
      end
    end
  end

  describe '.available_to_user?' do
    # The report definition the Superset gate keys off of; present in every example so that a
    # `false` result is attributable to the authorization scope, not to missing data.
    let!(:report_definition) { create(:op_analytics_report) }
    let(:user) { create(:acl_user) }
    let(:role) { create(:role, can_view_assigned_reports: true) }
    let(:collection) { create(:collection) }

    # Isolate the per-user authorization decision; .available? has its own coverage above.
    before { allow(described_class).to receive(:available?).and_return(true) }

    it 'is available to a user granted access to the Superset report definition' do
      setup_access_control(user, role, collection)
      collection.set_viewables({ reports: [report_definition.id] })

      expect(described_class.available_to_user?(user)).to eq(true)
    end

    it 'is unavailable to a user who has not been granted the Superset report definition' do
      # report_definition exists but is granted to no one, so only the viewable_by(user)
      # guard — not absent data — makes this false.
      expect(described_class.available_to_user?(user)).to eq(false)
    end

    it 'is unavailable when Superset itself is unavailable, even for a permitted user' do
      setup_access_control(user, role, collection)
      collection.set_viewables({ reports: [report_definition.id] })
      allow(described_class).to receive(:available?).and_return(false)

      expect(described_class.available_to_user?(user)).to eq(false)
    end
  end

  describe '.available_superset_roles' do
    context 'when Superset is not configured' do
      before { allow(api).to receive(:available?).and_return(false) }

      it 'returns default roles without making API calls' do
        expect(api).not_to receive(:roles)
        expect(described_class.available_superset_roles).to eq(described_class.default_roles)
      end
    end

    context 'when Superset is configured and API returns roles' do
      before do
        allow(api).to receive(:available?).and_return(true)
        allow(api).to receive(:roles).and_return(
          'result' => [
            { 'name' => 'Green River Admin' },
            { 'name' => 'Report Runner' },
            { 'name' => 'Admin' },
            { 'name' => 'Public' },
          ],
        )
      end

      it 'returns roles excluding ignored ones' do
        roles = described_class.available_superset_roles
        expect(roles).to contain_exactly('Green River Admin', 'Report Runner')
      end
    end

    context 'when Superset is configured but API returns no valid roles' do
      before do
        allow(api).to receive(:available?).and_return(true)
        allow(api).to receive(:roles).and_return(
          'result' => [{ 'name' => 'Admin' }, { 'name' => 'Public' }],
        )
      end

      it 'falls back to default roles' do
        expect(described_class.available_superset_roles).to eq(described_class.default_roles)
      end
    end

    context 'when Superset is configured but API raises HostResolutionError' do
      let(:error) { Curl::Err::HostResolutionError.new('could not resolve') }

      before do
        allow(api).to receive(:available?).and_return(true)
        allow(api).to receive(:roles).and_raise(error)
      end

      it 'reports the error and returns default roles' do
        expect(UnifiedErrorReporter).to receive(:call).with(error, a_string_matching(/Superset roles/))
        expect(described_class.available_superset_roles).to eq(described_class.default_roles)
      end
    end

    context 'when Superset is configured but API returns unparseable JSON' do
      let(:error) { JSON::ParserError.new('unexpected token') }

      before do
        allow(api).to receive(:available?).and_return(true)
        allow(api).to receive(:roles).and_raise(error)
      end

      it 'reports the error and returns default roles' do
        expect(UnifiedErrorReporter).to receive(:call).with(error, a_string_matching(/Superset roles/))
        expect(described_class.available_superset_roles).to eq(described_class.default_roles)
      end
    end
  end

  describe '.superset_admin_user?' do
    def with_env(env)
      stub_const('ENV', ENV.to_h.except('SUPERSET_PRIVILEGED_DOMAINS', 'SUPERSET_PRIVILEGED_EMAILS').merge(env))
    end

    it 'accepts the default domains when SUPERSET_PRIVILEGED_DOMAINS is unset' do
      with_env({})
      expect(described_class.superset_admin_user?('someone@greenriver.org')).to be(true)
      expect(described_class.superset_admin_user?('someone@greenriver.com')).to be(true)
      expect(described_class.superset_admin_user?('someone@example.org')).to be(false)
    end

    it 'replaces the default domains with SUPERSET_PRIVILEGED_DOMAINS' do
      with_env('SUPERSET_PRIVILEGED_DOMAINS' => 'example.org, @Partner.example.com')
      expect(described_class.superset_admin_user?('someone@example.org')).to be(true)
      expect(described_class.superset_admin_user?('someone@partner.example.com')).to be(true)
      expect(described_class.superset_admin_user?('someone@greenriver.org')).to be(false)
    end

    it 'accepts no domain when SUPERSET_PRIVILEGED_DOMAINS is empty' do
      with_env('SUPERSET_PRIVILEGED_DOMAINS' => '')
      expect(described_class.superset_admin_user?('someone@greenriver.org')).to be(false)
    end

    it 'matches only the whole domain after the @' do
      with_env({})
      expect(described_class.superset_admin_user?('someone@notgreenriver.org')).to be(false)
    end

    it 'matches the domain case-insensitively' do
      with_env({})
      expect(described_class.superset_admin_user?('someone@GreenRiver.org')).to be(true)
    end

    it 'matches SUPERSET_PRIVILEGED_EMAILS entries case-insensitively and ignores surrounding spaces' do
      with_env('SUPERSET_PRIVILEGED_EMAILS' => 'other@example.org,  Someone@Example.org ')
      expect(described_class.superset_admin_user?('someone@example.org')).to be(true)
      expect(described_class.superset_admin_user?('third@example.org')).to be(false)
    end

    it 'returns false for a blank email' do
      with_env('SUPERSET_PRIVILEGED_DOMAINS' => '', 'SUPERSET_PRIVILEGED_EMAILS' => '')
      expect(described_class.superset_admin_user?(nil)).to be(false)
      expect(described_class.superset_admin_user?('')).to be(false)
    end
  end

  describe '.effective_roles_for' do
    before do
      stub_const('ENV', ENV.to_h.except('SUPERSET_PRIVILEGED_DOMAINS', 'SUPERSET_PRIVILEGED_EMAILS'))
    end

    def user_with(email:, roles:)
      build(:user, email: email, superset_roles: roles)
    end

    it 'returns Report Runner for a non-Green River user with empty roles' do
      user = user_with(email: 'someone@example.org', roles: [])
      expect(described_class.effective_roles_for(user)).to eq(['Report Runner'])
    end

    it 'returns Report Runner and Green River Admin for an @greenriver.org user with empty roles' do
      user = user_with(email: 'someone@greenriver.org', roles: [])
      expect(described_class.effective_roles_for(user)).to contain_exactly('Report Runner', 'Green River Admin')
    end

    it 'returns Report Runner and Green River Admin for an @greenriver.com user with empty roles' do
      user = user_with(email: 'someone@greenriver.com', roles: [])
      expect(described_class.effective_roles_for(user)).to contain_exactly('Report Runner', 'Green River Admin')
    end

    it 'treats blank strings as empty roles' do
      user = user_with(email: 'someone@example.org', roles: [''])
      expect(described_class.effective_roles_for(user)).to eq(['Report Runner'])
    end

    it 'returns explicit roles as given for a Green River user' do
      user = user_with(email: 'someone@greenriver.org', roles: ['Report Creator'])
      expect(described_class.effective_roles_for(user)).to eq(['Report Creator'])
    end

    it 'removes the Green River admin roles from a non-Green River user' do
      user = user_with(email: 'someone@example.org', roles: ['Green River Admin', 'Data - Green River Admin', 'Report Creator'])
      expect(described_class.effective_roles_for(user)).to eq(['Report Creator'])
    end

    it 'returns Report Runner for a non-Green River user whose only role is Green River Admin' do
      user = user_with(email: 'someone@example.org', roles: ['Green River Admin'])
      expect(described_class.effective_roles_for(user)).to eq(['Report Runner'])
    end

    it 'treats an email in SUPERSET_PRIVILEGED_EMAILS as a superset admin' do
      stub_const('ENV', ENV.to_h.merge('SUPERSET_PRIVILEGED_EMAILS' => 'other@example.org,someone@example.org'))
      user = user_with(email: 'someone@example.org', roles: ['Green River Admin'])
      expect(described_class.effective_roles_for(user)).to eq(['Green River Admin'])
    end

    it 'adds no defaults to a true user who holds only a role outside CUSTOM_ROLES' do
      user = user_with(email: 'someone@greenriver.org', roles: ['Mystery Role'])
      expect(described_class.effective_roles_for(user)).to eq(['Mystery Role'])
    end

    it 'adds Report Runner and Green River Admin to a Green River target whose roles are all unknown to Superset' do
      user = user_with(email: 'someone@greenriver.org', roles: ['Mystery Role'])
      expect(described_class.effective_roles_for(user, as_target: true)).to contain_exactly('Mystery Role', 'Report Runner', 'Green River Admin')
    end

    it 'adds only Report Runner to a non-Green River target whose roles are all unknown to Superset' do
      user = user_with(email: 'someone@example.org', roles: ['Mystery Role'])
      expect(described_class.effective_roles_for(user, as_target: true)).to contain_exactly('Mystery Role', 'Report Runner')
    end

    it 'drops Green River-only roles from a non-Green River target before deciding whether to add defaults' do
      user = user_with(email: 'someone@example.org', roles: ['Green River Admin', 'Mystery Role'])
      expect(described_class.effective_roles_for(user, as_target: true)).to contain_exactly('Mystery Role', 'Report Runner')
    end

    it 'adds no defaults to a target holding at least one known role' do
      user = user_with(email: 'someone@greenriver.org', roles: ['Mystery Role', 'Report Creator'])
      expect(described_class.effective_roles_for(user, as_target: true)).to contain_exactly('Mystery Role', 'Report Creator')
    end
  end
end
