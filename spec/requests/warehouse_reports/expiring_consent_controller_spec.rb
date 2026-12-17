###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'WarehouseReports::ExpiringConsentController', type: :request do
  let!(:user) { create(:acl_user) }
  let!(:collection) { create(:collection) }
  let!(:role) { create(:report_viewer, can_view_clients: true) }
  let!(:report) { create(:touch_point_report, url: 'warehouse_reports/expiring_consent', name: 'Expiring Consent') }
  let(:tag) { create(:coc_roi_tag) }
  let(:today) { Date.current }
  let(:release_duration) { 'One Year' }
  let(:name_collection) { Collection.system_collection(:data_sources) }

  # `GrdaWarehouse::Config.get` caches the settings row at the class level for 30 seconds,
  # independent of each example's DB transaction rollback.
  after { GrdaWarehouse::Config.invalidate_cache }

  # A non-leap date keeps `+ 1.year` math exact.
  around { |example| travel_to(Date.new(2026, 6, 15)) { example.run } }

  before do
    GrdaWarehouse::Config.first_or_create.update!(release_duration: release_duration)
    GrdaWarehouse::Config.invalidate_cache
    Collection.maintain_system_groups
    collection.set_viewables({ reports: [report.id] })
    setup_access_control(user, role, collection)
    setup_access_control(user, create(:role, can_view_clients: true, can_view_client_name: true), name_collection)
    sign_in user
  end

  # Callbacks would sync the client and rebuild its ROI; these examples set the ROI rows directly.
  def consent_file(signed_on: nil, uploaded_on: today, confirmed: false, client: create(:grda_warehouse_hud_client))
    create(
      :client_file,
      client: client,
      tags: [tag],
      callbacks_skipped: true,
      consent_form_signed_on: signed_on,
      consent_form_confirmed: confirmed,
      created_at: uploaded_on,
    )
  end

  def expiring_roi(client)
    create(:client_roi_authorization, destination_client: client, status: 'full', starts_at: today - 1.year, expires_at: today + 10.days)
  end

  def relate(client, confidential: false, end_date: nil)
    related = create(:user)
    GrdaWarehouse::UserClient.create!(user_id: related.id, client_id: client.id, confidential: confidential, end_date: end_date)
    related
  end

  # Tables render in page order: unconfirmed, expiring within 30 days, expired.
  def sections
    tables = Nokogiri::HTML(response.body).css('.warehouse-reports__expiring-consent table')
    [:unconfirmed, :expiring, :expired].zip(tables).to_h
  end

  def client_ids_in(table)
    table.css('tbody a').map { |a| a['href'][/\/clients\/(\d+)/, 1].to_i }
  end

  # @return [Hash{String => String}] the client's row, keyed by column header
  def row_for(table, client)
    headers = table.css('thead th').map { |th| th.text.strip }
    row = table.css('tbody tr').find { |tr| tr.at_css('a')['href'].match?(/\/clients\/#{client.id}(\D|\z)/) }
    headers.zip(row.css('td').map { |td| td.text.squish }).to_h
  end

  def query_count(pattern)
    count = 0
    counter = ->(*, payload) { count += 1 if payload[:sql].match?(pattern) }
    ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') { yield }
    count
  end

  it 'lists a newly uploaded unconfirmed form' do
    client = create(:grda_warehouse_hud_client)
    create(:client_file, client: client, tags: [tag], effective_date: today - 1.month, consent_form_confirmed: false)
    expect(client.reload.consent_form_signed_on).to be_nil

    get warehouse_reports_expiring_consent_index_path

    expect(client_ids_in(sections[:unconfirmed])).to contain_exactly(client.id)
  end

  it 'places clients in each section' do
    unconfirmed = consent_file(signed_on: today - 1.month).client
    expiring = create(:grda_warehouse_hud_client)
    expiring_roi(expiring)
    expired = consent_file(signed_on: today - 1.year - 1.day, confirmed: true).client

    get warehouse_reports_expiring_consent_index_path

    expect(response).to have_http_status(:ok)
    expect(client_ids_in(sections[:unconfirmed])).to contain_exactly(unconfirmed.id)
    expect(client_ids_in(sections[:expiring])).to contain_exactly(expiring.id)
    expect(client_ids_in(sections[:expired])).to contain_exactly(expired.id)
    expect(row_for(sections[:unconfirmed], unconfirmed)['Expiration Date']).to eq((today - 1.month + 1.year).to_s)
    expect(row_for(sections[:expiring], expiring)['Expiration Date']).to eq((today + 10.days).to_s)
    expect(row_for(sections[:expired], expired)['Expiration Date']).to eq((today - 1.day).to_s)
    expect(row_for(sections[:unconfirmed], unconfirmed)['Signed On']).to eq((today - 1.month).to_s)
  end

  it 'marks an unsigned form with its upload date' do
    client = consent_file(uploaded_on: today - 1.month).client

    get warehouse_reports_expiring_consent_index_path

    expect(row_for(sections[:unconfirmed], client)['Signed On']).to eq("Needs signed date (uploaded #{today - 1.month})")
  end

  it 'lists active, non-confidential related users' do
    client = consent_file(signed_on: today - 1.month).client
    active = relate(client)
    confidential = relate(client, confidential: true)
    ended = relate(client, end_date: today - 1.day)

    get warehouse_reports_expiring_consent_index_path

    related = row_for(sections[:unconfirmed], client)['Related Users']
    expect(related).to include(active.email)
    expect(related).not_to include(confidential.email)
    expect(related).not_to include(ended.email)
  end

  it 'masks the name and related users of a client hidden from the viewer' do
    restricted = create(:grda_warehouse_hud_client, FirstName: 'Hiddenfirst', LastName: 'Hiddenlast')
    expiring_roi(restricted)
    hidden = relate(restricted)
    create(:warehouse_client, source: create(:authoritative_hud_client), destination: restricted)
    DestinationClientRestriction.new(restricted).restrict!(user: user)
    visible_client = create(:grda_warehouse_hud_client, FirstName: 'Shownfirst', LastName: 'Shownlast')
    expiring_roi(visible_client)
    visible = relate(visible_client)

    get warehouse_reports_expiring_consent_index_path

    expect(row_for(sections[:expiring], restricted)['Client']).not_to include('Hiddenfirst', 'Hiddenlast')
    expect(row_for(sections[:expiring], visible_client)['Client']).to include('Shownfirst')
    expect(row_for(sections[:expiring], restricted)['Related Users']).to eq('')
    expect(response.body).not_to include(hidden.email)
    expect(row_for(sections[:expiring], visible_client)['Related Users']).to include(visible.email)
  end

  context 'when the viewer can see names in only one data source' do
    let(:permitted_source) { create(:grda_warehouse_hud_client, data_source: create(:source_data_source)) }
    let(:other_source) { create(:grda_warehouse_hud_client, data_source: create(:source_data_source, name: 'Other Vendor')) }
    let(:permitted_client) { create(:grda_warehouse_hud_client, FirstName: 'Permittedfirst') }
    let(:other_client) { create(:grda_warehouse_hud_client, FirstName: 'Otherfirst') }
    let(:name_collection) do
      create(:collection).tap { |c| c.set_viewables({ data_sources: [permitted_source.data_source_id] }) }
    end

    before do
      [[permitted_source, permitted_client], [other_source, other_client]].each do |source, destination|
        create(:warehouse_client, source: source, destination: destination)
        project = create(:hud_project, data_source: source.data_source)
        create(:hud_enrollment, data_source_id: source.data_source_id, PersonalID: source.PersonalID, ProjectID: project.ProjectID)
      end
    end

    it 'masks the name and related users only for clients in the other data source' do
      expiring_roi(permitted_client)
      expiring_roi(other_client)
      permitted_user = relate(permitted_client)
      other_user = relate(other_client)

      get warehouse_reports_expiring_consent_index_path

      expect(row_for(sections[:expiring], permitted_client)['Client']).to include('Permittedfirst')
      expect(row_for(sections[:expiring], permitted_client)['Related Users']).to include(permitted_user.email)
      expect(row_for(sections[:expiring], other_client)['Client']).not_to include('Otherfirst')
      expect(row_for(sections[:expiring], other_client)['Related Users']).to eq('')
      expect(response.body).not_to include(other_user.email)
    end
  end

  it 'loads related users without a query per client' do
    relate(consent_file(signed_on: today - 1.month).client)
    # The first request after `sign_in` skips the session's user lookup; measure from the second.
    get warehouse_reports_expiring_consent_index_path
    one_client = query_count(/FROM "(users|user_clients)"/) { get warehouse_reports_expiring_consent_index_path }
    2.times { relate(consent_file(signed_on: today - 1.month).client) }
    three_clients = query_count(/FROM "(users|user_clients)"/) { get warehouse_reports_expiring_consent_index_path }

    expect(client_ids_in(sections[:unconfirmed]).size).to eq(3)
    expect(three_clients).to eq(one_client)
  end

  context 'with a user who has not been granted the report' do
    let(:other_user) { create(:acl_user) }

    it 'refuses the request' do
      consent_file(signed_on: today - 1.month)
      other_report = create(:touch_point_report, url: 'warehouse_reports/touch_point_exports', name: 'Other Report')
      other_collection = create(:collection)
      other_collection.set_viewables({ reports: [other_report.id] })
      setup_access_control(other_user, create(:report_viewer), other_collection)
      sign_in other_user

      get warehouse_reports_expiring_consent_index_path

      expect(response).to redirect_to(other_user.my_root_path)
      expect(flash[:alert]).to eq('Sorry you are not authorized to do that.')
    end
  end
end
