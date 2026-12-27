###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require 'tmpdir'

RSpec.describe 'Knowledge base pages', type: :request do
  # No roles, so no warehouse permissions
  let(:user) { create(:acl_user) }

  around do |example|
    Dir.mktmpdir do |dir|
      @root = dir
      example.run
    end
  end

  before do
    allow(Kb::Library).to(receive(:new).and_wrap_original { |original, **options| original.call(**options, root: @root) })
    allow(GrdaWarehouse::Config).to receive(:cas_enabled?).and_return(false)

    write_index('reports', title: 'Reports', summary: 'Running and reading reports', position: 2)
    write_index('reports/hud', title: 'HUD', summary: 'Reports that HUD defines')
    write_index('clients', title: 'Clients', summary: 'Client records', position: 3)
    write_index('projects', title: 'Projects', summary: 'Organizations and projects', position: 1)
    write_index('cas', title: 'CAS', summary: 'Matching', position: 4)
    write_index('enrollments', title: 'Enrollments', summary: 'Intake to exit', position: 5)

    write_entry('clients/photos', title: 'Client photos', summary: 'Adding a photo')
    write_entry('projects/funders', title: 'Funders', summary: 'Who pays')
    write_entry('reports/hud/apr', title: 'Running the APR', summary: 'Annual report')
    write_entry('reports/hmis-forms', title: 'HMIS form reports', summary: 'Forms', portals: ['hmis'])
    write_entry('reports/overview', title: 'Report overview', summary: 'What reports show')
    write_entry('reports/exports/csv', title: 'Exporting a CSV', summary: 'How to export', body: 'Some **bold** text and [a link](../overview.md).')
    write_entry('cas/referrals', title: 'CAS referrals', summary: 'Referring', requires_features: ['cas'])
    write_entry('enrollments/intake', title: 'HMIS intake', summary: 'Enrolling', portals: ['hmis'])
  end

  def write_entry(slug, body: 'The body.', **fields)
    path = File.join(@root, "#{slug}.md")
    FileUtils.mkdir_p(File.dirname(path))
    frontmatter = { portals: ['warehouse'] }.merge(fields).deep_stringify_keys
    File.write(path, "#{frontmatter.to_yaml}---\n\n#{body}\n")
  end

  def write_index(folder, **fields)
    path = File.join(@root, folder, 'index.md')
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, "#{fields.deep_stringify_keys.to_yaml}---\n")
  end

  def page
    Nokogiri::HTML(response.body)
  end

  def page_text
    Nokogiri::HTML(response.body).text
  end

  context 'when logged out' do
    it 'requires login on every page' do
      ['/kb', '/kb/reports', '/kb/reports/overview'].each do |path|
        expect_unauthenticated_warehouse_request { get(path) }
      end
    end

    it 'returns the user to the page after login', :devise_only do
      get '/kb/reports/exports/csv'
      post user_session_path(user: { email: user.email, password: user.password })

      expect(response).to redirect_to('/kb/reports/exports/csv')
    end
  end

  context 'when logged in without any permissions' do
    before { sign_in(user) }

    # Leaves out the categories whose only entries are unavailable (cas) or for HMIS (enrollments)
    it 'lists categories by position, with links and summaries but no entries' do
      get '/kb'

      expect(response).to have_http_status(:ok)
      category_links = page.css('h2 a').map { |link| [link.text, link['href']] }
      expect(category_links).to eq([['Projects', '/kb/projects'], ['Reports', '/kb/reports'], ['Clients', '/kb/clients']])
      expect(page_text).to include('Running and reading reports')
      expect(page_text).not_to include('Report overview')
    end

    it 'shows a category with its own entries, then a section for each subfolder' do
      get '/kb/reports'

      expect(response).to have_http_status(:ok)
      expect(page.css('h1').text).to include('Reports')
      expect(page.css('h2').map(&:text)).to include('Exports', 'HUD')
      expect(page_text).to include('Running and reading reports', 'Reports that HUD defines', 'What reports show')
      entry_paths = page.css('a[href^="/kb/reports/"]').map { |link| link['href'] }
      expect(entry_paths).to eq(['/kb/reports/overview', '/kb/reports/exports/csv', '/kb/reports/hud/apr'])
      expect(page_text).not_to include('HMIS form reports')
    end

    it 'searches available entries' do
      get '/kb', params: { q: 'exporting' }

      expect(response).to have_http_status(:ok)
      page = Nokogiri::HTML(response.body)
      expect(page.css('a[href="/kb/reports/exports/csv"]').text).to eq('Exporting a CSV')
      expect(page.css('input[name="q"]').first['value']).to eq('exporting')
      expect(page_text).not_to include('Report overview')
    end

    it 'says when a search finds nothing, including for an unavailable entry' do
      get '/kb', params: { q: 'referrals' }

      expect(response).to have_http_status(:ok)
      expect(page_text).to include('No help matches your search.')
      expect(page_text).not_to include('CAS referrals')
    end

    it 'does not find an HMIS-only entry in a search' do
      get '/kb', params: { q: 'intake' }

      expect(response).to have_http_status(:ok)
      expect(page_text).to include('No help matches your search.')
      expect(page_text).not_to include('HMIS intake')
    end

    it 'lists the categories when the search is blank' do
      get '/kb', params: { q: ' ' }

      expect(page.css('h2 a').map(&:text)).to eq(['Projects', 'Reports', 'Clients'])
    end

    it 'shows an entry' do
      get '/kb/reports/exports/csv'

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('<strong>bold</strong>', '<a href="/kb/reports/overview">a link</a>')
      expect(Nokogiri::HTML(response.body).css('h1').text).to include('Exporting a CSV')
      expect(Nokogiri::HTML(response.body).css('.kb-page__summary').text).to eq('How to export')
      expect(page_text).not_to include('not available on this installation')
    end

    it 'shows an unavailable entry with a note' do
      get '/kb/cas/referrals'

      expect(response).to have_http_status(:ok)
      expect(page_text).to include('CAS referrals', 'not available on this installation')
    end

    it 'shows an HMIS-only entry with no note' do
      get '/kb/enrollments/intake'

      expect(response).to have_http_status(:ok)
      expect(page_text).to include('HMIS intake')
      expect(Nokogiri::HTML(response.body).css('.kb-page .alert')).to be_empty
    end

    # One request per example: the test sign-in doesn't outlast a request that raises
    {
      '/kb/unknown' => 'an unknown category',
      '/kb/reports/unknown' => 'an unknown entry',
      '/kb/reports/overview.json' => 'an entry with a format',
      '/kb/reports/exports' => 'a subfolder',
      '/kb/reports/hud' => 'a subfolder with an index.md',
      '/kb/reports/index' => 'an index.md',
      '/kb/cas' => 'a category with only unavailable entries',
      '/kb/enrollments' => 'a category with only HMIS entries',
    }.each do |path, description|
      it "returns 404 for #{path}, #{description}" do
        get path

        expect(response).to have_http_status(:not_found)
      end
    end
  end
end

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

  it 'does not suggest an HMIS-only entry' do
    create(:app_config_property, key: 'kb/help_link_enabled', value: true)
    entries = ['warehouse', 'hmis'].map do |portal|
      Kb::Entry.new(
        slug: "clients/#{portal}",
        title: "For #{portal}",
        summary: 'A summary',
        body: 'The body.',
        portals: [portal],
        topics: ['duplicate-clients'],
      )
    end
    allow_any_instance_of(Kb::Library).to receive(:all).and_return(entries)

    get client_matches_path
    expect(support_links.map(&:first)).to eq(['Knowledge Base', 'For warehouse'])
  end

  it 'has only the Knowledge Base link on a page with no topics' do
    create(:app_config_property, key: 'kb/help_link_enabled', value: true)

    get '/kb'

    expect(suggested_headers).to be_empty
    expect(support_links).to eq([['Knowledge Base', '/kb', '_blank']])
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

  it 'has no knowledge base links with the flag off, while /kb still works' do
    get client_matches_path
    expect(support_links).to be_empty

    get '/kb'
    expect(response).to have_http_status(:ok)
    expect(support_links).to be_empty
  end

  it 'renders every real category' do
    Kb::Library.new(portal: 'warehouse').categories.each do |category|
      get "/kb/#{category.slug}"
      expect(response).to have_http_status(:ok), category.slug
    end
  end

  it 'renders every real entry' do
    Kb::Library.new(portal: 'warehouse').all.each do |entry|
      get "/kb/#{entry.slug}"
      expect(response).to have_http_status(:ok), entry.slug
    end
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
      expect(suggested_paths).to eq(['/kb/reports/hud/annual-performance-report', '/kb/reports/using-reports/report-filters']), path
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
      expect(suggested_paths).to eq(['/kb/reports/hud/system-performance-measures', '/kb/reports/using-reports/report-filters']), path
    end

    get hud_reports_legacy_spms_path
    expect(response).to have_http_status(:ok)
    expect(suggested_paths).to be_empty
  end
end

# The help that replaced the admin Getting Started page
RSpec.describe 'Access controls help', type: :request do
  let(:user) { create(:acl_user) }
  let(:role) { create(:role, can_edit_users: true, can_edit_roles: true, can_edit_collections: true) }
  let(:entry_path) { '/kb/administration/access/warehouse-access-controls' }

  before do
    # Cached for a minute, so another spec's answer could be used
    allow(User).to receive(:anyone_using_acls?).and_return(true)
    setup_access_control(user, role, create(:collection))
    sign_in(user)
  end

  def page
    Nokogiri::HTML(response.body)
  end

  # Links to the entry from the page itself, not from Getting Started in the menu
  def browsing_links
    page.css("a[href='#{entry_path}']:not(.nav-link)")
  end

  it 'opens from links to the old page' do
    get '/admin/access_overviews'
    expect(response).to redirect_to(entry_path)

    follow_redirect!
    expect(response).to have_http_status(:ok)
  end

  it 'is linked from the Access menu and suggested on the access admin pages' do
    create(:app_config_property, key: 'kb/help_link_enabled', value: true)

    [admin_access_controls_path, admin_roles_path, admin_user_groups_path, admin_collections_path].each do |path|
      get path

      expect(response).to have_http_status(:ok), path
      getting_started = page.css("#warehouse-administration-submenu a[href='#{entry_path}']")
      expect(getting_started.map { |link| link.text.strip }).to include('Getting Started'), path
      expect(page.css("#support-submenu a[href='#{entry_path}']")).to be_one, path
    end
  end

  it 'leaves the import page reachable from the access controls page' do
    get admin_access_controls_path

    expect(page.css("a[href='#{admin_acl_imports_path}']")).to be_one
  end

  it 'is left out of browsing when no one uses access controls' do
    # Keeps the category open for its HMIS entry
    allow(HmisEnforcement).to receive(:hmis_enabled?).and_return(true)

    get '/kb/administration'
    expect(browsing_links).to be_one

    allow(User).to receive(:anyone_using_acls?).and_return(false)
    get '/kb/administration'
    expect(response).to have_http_status(:ok)
    expect(browsing_links).to be_empty
  end

  it 'keeps the Warehouse Admin menu open, but not on other help' do
    get '/admin/access_overviews'
    follow_redirect!
    expect(page.css('#warehouse-administration-submenu.show')).to be_one

    get '/kb/clients/duplicate-clients'
    expect(page.css('#warehouse-administration-submenu')).to be_one
    expect(page.css('#warehouse-administration-submenu.show')).to be_empty
  end

  it 'links to the access admin pages' do
    get entry_path

    # Leaves out glossary links, which change as terms are added
    page_links = page.css('.kb-entry__body a:not([href^="/kb/glossary/"])')
    hrefs = page_links.map { |link| link['href'] }
    expect(hrefs).to contain_exactly(
      admin_roles_path,
      admin_user_groups_path,
      admin_users_path,
      admin_collections_path,
      admin_access_controls_path,
      admin_acl_imports_path,
    )
  end
end

# The help that replaced the HMIS admin Getting Started page
RSpec.describe 'HMIS access controls help', type: :request do
  let!(:data_source) { create(:hmis_data_source) }
  let(:user) { create(:acl_user) }
  let(:entry_path) { '/kb/administration/access/hmis-access-controls' }

  before do
    # Grants HMIS admin access to the user signed in to the warehouse
    create_access_control(Hmis::User.find(user.id), [])
    sign_in(user)
  end

  def page
    Nokogiri::HTML(response.body)
  end

  # Links to the entry from the page itself, not from Getting Started in the menu
  def browsing_links
    page.css("a[href='#{entry_path}']:not(.nav-link)")
  end

  it 'opens from links to the old page' do
    get '/hmis_admin/access_overviews'
    expect(response).to redirect_to(entry_path)

    follow_redirect!
    expect(response).to have_http_status(:ok)
  end

  it 'is linked from the Access menu and suggested on the HMIS access admin pages' do
    create(:app_config_property, key: 'kb/help_link_enabled', value: true)
    admin_paths = [
      hmis_admin_access_controls_path,
      hmis_admin_roles_path,
      hmis_admin_user_groups_path,
      hmis_admin_groups_path,
      hmis_admin_users_path,
    ]

    admin_paths.each do |path|
      get path

      expect(response).to have_http_status(:ok), path
      getting_started = page.css("#hmis-admin-submenu a[href='#{entry_path}']")
      expect(getting_started.map { |link| link.text.strip }).to eq(['Getting Started']), path
      expect(page.css("#support-submenu a[href='#{entry_path}']")).to be_one, path
    end
  end

  it 'keeps the HMIS Admin menu open, but not on other help' do
    get entry_path
    expect(page.css('#hmis-admin-submenu.show')).to be_one

    ['/kb/clients/duplicate-clients', '/kb/administration/access/warehouse-access-controls'].each do |path|
      get path
      expect(page.css('#hmis-admin-submenu')).to be_one, path
      expect(page.css('#hmis-admin-submenu.show')).to be_empty, path
    end
  end

  it 'is left out of browsing when HMIS is off' do
    # Keeps the category open for its warehouse entry
    allow(User).to receive(:anyone_using_acls?).and_return(true)

    get '/kb/administration'
    expect(browsing_links).to be_one

    allow(HmisEnforcement).to receive(:hmis_enabled?).and_return(false)
    get '/kb/administration'
    expect(response).to have_http_status(:ok)
    expect(browsing_links).to be_empty
  end

  it 'links to the HMIS access admin pages' do
    get entry_path

    # Leaves out glossary links, which change as terms are added
    page_links = page.css('.kb-entry__body a:not([href^="/kb/glossary/"])')
    hrefs = page_links.map { |link| link['href'] }
    expect(hrefs).to contain_exactly(
      hmis_admin_roles_path,
      hmis_admin_user_groups_path,
      hmis_admin_users_path,
      hmis_admin_groups_path,
      hmis_admin_access_controls_path,
    )
  end
end
