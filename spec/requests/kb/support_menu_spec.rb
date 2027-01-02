###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

# The real entries, and the links to them from the pages that declare their topics
RSpec.describe 'Knowledge base links in the Support menu', type: :request do
  let(:user) { create(:acl_user) }
  let(:data_source) { create(:source_data_source) }
  let(:collection) { create(:collection) }

  before do
    collection.set_viewables({ data_sources: [data_source.id] })
    setup_access_control(user, create(:role, can_edit_clients: true, can_upload_hud_zips: true, can_view_projects: true), collection)
    sign_in(user)
  end

  # The Support menu's links, as [text, href, target]
  def support_links
    links = Nokogiri::HTML(response.body).css('#support-submenu a')
    links.map { |link| [link.text.strip, link['href'], link['target']] }
  end

  def suggested_headers
    headers = Nokogiri::HTML(response.body).css('#support-submenu .group-header')
    headers.map { |header| header.text.strip }
  end

  it 'suggests the entries that cover the page, in a new tab' do
    create(:app_config_property, key: 'kb/help_link_enabled', value: true)
    entries_by_page = {
      client_matches_path => 'clients/duplicate-clients',
      data_source_uploads_path(data_source) => 'imports-and-exports/imports/upload-hmis-csv',
    }

    entries_by_page.each do |page_path, slug|
      title = Kb::Library.new(portal: 'warehouse').find_by_slug(slug).title

      get page_path
      expect(suggested_headers).to eq(['Suggested'])
      expect(support_links).to eq([['Knowledge Base', '/kb', '_blank'], [title, "/kb/#{slug}", '_blank']])
    end
  end

  it 'keeps the menu open on every knowledge base page, but not elsewhere' do
    create(:app_config_property, key: 'kb/help_link_enabled', value: true)

    ['/kb', '/kb/clients', '/kb/clients/duplicate-clients'].each do |path|
      get path
      page = Nokogiri::HTML(response.body)
      expect(page.css('#support-submenu.show')).to be_one, path
    end

    get client_matches_path
    page = Nokogiri::HTML(response.body)
    expect(page.css('#support-submenu.show')).to be_empty
  end
end

# The APR and SPM entries, on the pages of the reports they describe
RSpec.describe 'HUD report help in the Support menu', type: :request do
  let(:user) { create(:acl_user) }

  before do
    create(:app_config_property, key: 'kb/help_link_enabled', value: true)
    sign_in(user)
  end

  def suggested_paths
    links = Nokogiri::HTML(response.body).css('#support-submenu .group a')
    links.map { |link| link['href'] }
  end

  def create_report(generator)
    create(
      :hud_reports_report_instance,
      user: user,
      report_name: generator.title,
      build_for_questions: generator.questions.keys,
      remaining_questions: [],
      options: { 'report_version' => 'fy2026' },
    )
  end

  it 'suggests the APR entry on APR pages, but not CE APR pages' do
    grant_hud_report(user, 'hud_reports/aprs')
    grant_hud_report(user, 'hud_reports/ce_aprs')
    report = create_report(HudApr::Generators::Apr::Fy2026::Generator)
    pages = [
      hud_reports_aprs_path,
      new_hud_reports_apr_path,
      history_hud_reports_aprs_path,
      hud_reports_apr_path(report),
      hud_reports_apr_question_path(apr_id: report.id, id: 'Question 6'),
      hud_reports_apr_question_cell_path(apr_id: report.id, question_id: 'Question 6', id: 'B2', table: 'Q6a'),
    ]

    pages.each do |path|
      get path
      expect(response).to have_http_status(:ok), path
      expect(suggested_paths.first).to eq('/kb/reports/hud/annual-performance-report'), path
    end

    get hud_reports_ce_aprs_path
    expect(response).to have_http_status(:ok)
    expect(suggested_paths).to be_empty
  end

  it 'suggests the SPM entry on SPM pages, but not legacy SPM pages' do
    grant_hud_report(user, 'hud_reports/spms')
    report = create_report(HudSpmReport::Generators::Fy2026::Generator)
    pages = [
      hud_reports_spms_path,
      new_hud_reports_spm_path,
      history_hud_reports_spms_path,
      hud_reports_spm_path(report),
      hud_reports_spm_measure_path(spm_id: report.id, id: 'Measure 1'),
      hud_reports_spm_measure_cell_path(spm_id: report.id, measure_id: 'Measure 1', id: 'B2', table: '1a'),
    ]

    pages.each do |path|
      get path
      expect(response).to have_http_status(:ok), path
      expect(suggested_paths.first).to eq('/kb/reports/hud/system-performance-measures'), path
    end

    get hud_reports_legacy_spms_path
    expect(response).to have_http_status(:ok)
    expect(suggested_paths).to be_empty
  end
end
