###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Admin::Dashboard::ImportsController, type: :request do
  let!(:user) { create(:acl_user) }
  let!(:role) { create(:admin_role, can_view_imports: true) }
  let!(:collection) { create(:collection) }
  let!(:imported_source) { create(:source_data_source, name: 'Imported Source') }
  let!(:empty_source) { create(:source_data_source, name: 'Empty Source') }

  before do
    collection.set_viewables({ data_sources: [imported_source.id, empty_source.id] })
    setup_access_control(user, role, collection)
    sign_in user
  end

  def create_import_log(source, status:, created_at: Time.current)
    loader_log = HmisCsvImporter::Loader::LoaderLog.create!(data_source_id: source.id, status: status, summary: {})
    HmisCsvImporter::ImportLog.create!(data_source: source, loader_log: loader_log, created_at: created_at, completed_at: created_at + 10.minutes)
  end

  def card_for(name)
    Nokogiri::HTML(response.body).at_xpath("//h4[normalize-space()='#{name}']/following-sibling::div[contains(@class, 'card')][1]")
  end

  describe 'GET index' do
    it 'shows the newest import for each viewable data source' do
      create_import_log(imported_source, status: :loaded, created_at: 2.days.ago)
      newest = create_import_log(imported_source, status: :failed, created_at: 1.day.ago)
      hidden_source = create(:source_data_source, name: 'Hidden Source')
      create_import_log(hidden_source, status: :loaded)

      get admin_dashboard_imports_path

      card = card_for('Imported Source')
      expect(card.at_css('a')['href']).to eq(import_path(newest))
      expect(card.css('td').map { |td| td.text.squish }).to include('failed')
      expect(card_for('Empty Source').text.squish).to include('Never run')
      expect(response.body).not_to include('Hidden Source')
    end

    it 'runs the same number of queries when more data sources have imports' do
      create_import_log(imported_source, status: :loaded)
      get admin_dashboard_imports_path # warm per-request caches outside the count
      one_import = index_query_count

      more_sources = Array.new(2) { |i| create(:source_data_source, name: "Extra Source #{i}") }
      more_sources.each { |source| create_import_log(source, status: :failed) }
      collection.set_viewables({ data_sources: [imported_source.id, empty_source.id, *more_sources.map(&:id)] })
      three_imports = index_query_count

      expect(Nokogiri::HTML(response.body).css('.card a[href^="/imports/"]').size).to eq(3)
      expect(three_imports).to eq(one_import)
    end
  end

  def index_query_count
    count = 0
    counter = ->(*, payload) { count += 1 unless payload[:name].in?(['SCHEMA', 'TRANSACTION']) || payload[:cached] }
    ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') { get admin_dashboard_imports_path }
    count
  end
end
