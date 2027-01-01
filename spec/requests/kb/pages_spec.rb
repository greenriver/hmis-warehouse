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

  def write_file(path, content)
    full_path = File.join(@root, path)
    FileUtils.mkdir_p(File.dirname(full_path))
    File.binwrite(full_path, content)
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

    it 'requires login for an image' do
      write_file('reports/images/form.png', 'image data')

      get '/kb/reports/images/form.png'

      expect(response).not_to be_successful
      expect(response.body).not_to include('image data')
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

    it 'shows an image in an entry and serves its file, without logging the image as activity' do
      image_data = "\x89PNG\r\n".b
      write_file('reports/images/form.png', image_data)
      write_entry('reports/filters', title: 'Filters', summary: 'Using filters', body: '![The form](images/form.png)')

      get '/kb/reports/filters'
      image_url = page.at_css('.kb-entry__body img')['src']
      expect { get(image_url) }.not_to change(ActivityLog, :count)

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq('image/png')
      expect(response.headers['Content-Disposition']).to start_with('inline')
      expect(response.body.b).to eq(image_data)
    end

    # One request per example: the test sign-in doesn't outlast a request that raises
    {
      '/kb/unknown' => 'an unknown category',
      '/kb/reports/unknown' => 'an unknown entry',
      '/kb/reports/overview.json' => 'an entry with a format',
      '/kb/reports/images/missing.png' => 'an unknown image',
      '/kb/..%2F..%2Fpublic/logo.png' => 'an image outside kb/',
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
