###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require 'tmpdir'
require_relative 'login_and_permissions'
require_relative '../../support/hmis_base_setup'

RSpec.describe 'Knowledge base queries', type: :request do
  # No access controls are created, so the user has no HMIS permissions
  include_context 'hmis base setup'

  around do |example|
    Dir.mktmpdir do |dir|
      @root = dir
      example.run
    end
  end

  before do
    allow(Kb::Library).to(receive(:new).and_wrap_original { |original, **options| original.call(**options, root: @root) })
    allow(GrdaWarehouse::Config).to receive(:cas_enabled?).and_return(false)

    write_index('enrollments', title: 'Enrollments', summary: 'Intake to exit', position: 2)
    write_index('clients', title: 'Clients', summary: 'Client records', position: 1)
    write_index('administration', title: 'Administration', summary: 'Setup', position: 3)
    write_index('cas', title: 'CAS', summary: 'Matching', position: 4)

    write_entry('clients/photos', title: 'Client photos', topics: ['photos', 'clients'])
    write_entry('clients/search', title: 'Finding a client', topics: ['clients'], portals: ['warehouse', 'hmis'])
    write_entry('enrollments/overview', title: 'Enrollment overview', body: 'See [exits](exits/exit-client.md), **now**.')
    write_entry('enrollments/exits/exit-client', title: 'Exiting a client', topics: ['exits'])
    # Not listed: the first is for the warehouse, and the second needs a feature that is off
    write_entry('administration/roles', title: 'Warehouse roles', topics: ['clients'], portals: ['warehouse'], body: 'Open [Roles](/admin/roles).')
    write_entry('cas/referrals', title: 'Referrals', topics: ['clients'], requires_features: ['cas'])
  end

  def write_entry(slug, body: 'The body.', **fields)
    path = File.join(@root, "#{slug}.md")
    FileUtils.mkdir_p(File.dirname(path))
    frontmatter = { summary: 'A summary', portals: ['hmis'] }.merge(fields).deep_stringify_keys
    File.write(path, "#{frontmatter.to_yaml}---\n\n#{body}\n")
  end

  def write_index(folder, **fields)
    path = File.join(@root, folder, 'index.md')
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, "#{fields.deep_stringify_keys.to_yaml}---\n")
  end

  def write_image(path, content)
    full_path = File.join(@root, path)
    FileUtils.mkdir_p(File.dirname(full_path))
    File.binwrite(full_path, content)
  end

  def run_query(query, **variables)
    response, result = post_graphql(**variables) { query }
    expect(response).to have_http_status(:ok), result.inspect
    result.fetch('data')
  end

  def ids(records)
    records.map { |record| record['id'] }
  end

  let(:topic_query) { 'query($topics: [String!]!) { kbTopic(topics: $topics) { id } }' }
  let(:search_query) { 'query($query: String!) { kbSearch(query: $query) { id } }' }
  let(:categories_query) { '{ kbCategories { id name summary entries { id } subcategories { id } } }' }
  let(:category_query) do
    <<~GRAPHQL
      query($path: String!) {
        kbCategory(path: $path) {
          id
          name
          summary
          entries { id title }
          subcategories { id name summary entries { id } subcategories { id } }
        }
      }
    GRAPHQL
  end
  let(:entry_query) do
    <<~GRAPHQL
      query($slug: String!) {
        kbEntry(slug: $slug) { id title summary available bodyHtml }
      }
    GRAPHQL
  end

  it 'requires login' do
    expect_unauthenticated_api_request { post_graphql { categories_query } }
    expect_unauthenticated_api_request { post_graphql(slug: 'clients/photos') { entry_query } }
  end

  it 'requires login for an image' do
    write_image('clients/images/form.png', 'image data')

    expect_unauthenticated_api_request { get('/hmis/kb_images/clients/images/form.png') }
  end

  context 'when logged in without any permissions' do
    before { hmis_login(user) }

    def topic(*topics)
      ids(run_query(topic_query, topics: topics)['kbTopic'])
    end

    def search(text)
      ids(run_query(search_query, query: text)['kbSearch'])
    end

    def category(path)
      run_query(category_query, path: path)['kbCategory']
    end

    def entry(slug)
      run_query(entry_query, slug: slug)['kbEntry']
    end

    describe 'kbTopic' do
      it 'returns listed entries in the order of the topics, each once' do
        expect(topic('exits', 'clients')).to eq(['enrollments/exits/exit-client', 'clients/photos', 'clients/search'])
        expect(topic('clients', 'exits', 'photos')).to eq(['clients/photos', 'clients/search', 'enrollments/exits/exit-client'])
      end

      it 'matches nothing for an unknown topic or an empty list' do
        expect(topic('unknown', 'exits')).to eq(['enrollments/exits/exit-client'])
        expect(topic('unknown')).to eq([])
        expect(topic).to eq([])
      end
    end

    describe 'kbCategories' do
      it 'returns top-level categories with listed entries, by position' do
        expect(run_query(categories_query)['kbCategories']).to eq(
          [
            {
              'id' => 'clients',
              'name' => 'Clients',
              'summary' => 'Client records',
              'entries' => [{ 'id' => 'clients/photos' }, { 'id' => 'clients/search' }],
              'subcategories' => [],
            },
            {
              'id' => 'enrollments',
              'name' => 'Enrollments',
              'summary' => 'Intake to exit',
              'entries' => [{ 'id' => 'enrollments/overview' }],
              'subcategories' => [{ 'id' => 'enrollments/exits' }],
            },
          ],
        )
      end
    end

    describe 'kbCategory' do
      it 'returns a category with its subfolders' do
        write_entry('enrollments/exits/deep/more', title: 'More')

        expect(category('enrollments')).to eq(
          'id' => 'enrollments',
          'name' => 'Enrollments',
          'summary' => 'Intake to exit',
          'entries' => [{ 'id' => 'enrollments/overview', 'title' => 'Enrollment overview' }],
          'subcategories' => [
            {
              'id' => 'enrollments/exits',
              'name' => 'Exits',
              'summary' => nil,
              'entries' => [{ 'id' => 'enrollments/exits/exit-client' }],
              'subcategories' => [{ 'id' => 'enrollments/exits/deep' }],
            },
          ],
        )
      end

      it 'is null for a subfolder, an unknown path, or a category with nothing listed' do
        ['enrollments/exits', 'unknown', '', 'administration', 'cas'].each do |path|
          expect(category(path)).to be_nil, path
        end
      end
    end

    describe 'kbSearch' do
      it 'returns listed entries, best match first' do
        write_entry('enrollments/photo-day', title: 'Events', body: 'Take photos.')

        expect(search('photo')).to eq(['clients/photos', 'enrollments/photo-day'])
      end

      it 'returns nothing when only unlisted entries match, nothing matches, or the text is blank' do
        ['roles', 'referrals', 'zzzzzz', '', '  '].each do |text|
          expect(search(text)).to eq([]), text.inspect
        end
      end
    end

    describe 'kbEntry' do
      it 'returns the entry with its body as HTML' do
        expect(entry('enrollments/overview')).to eq(
          'id' => 'enrollments/overview',
          'title' => 'Enrollment overview',
          'summary' => 'A summary',
          'available' => true,
          'bodyHtml' => %(<p>See <a href="/kb/enrollments/exits/exit-client">exits</a>, <strong>now</strong>.</p>\n),
        )
      end

      it 'opens an entry whose features are off, marked as unavailable' do
        expect(entry('cas/referrals')).to include('title' => 'Referrals', 'available' => false)
      end

      it 'opens a warehouse-only entry, without links to warehouse pages' do
        expect(entry('administration/roles')).to include('available' => true, 'bodyHtml' => "<p>Open Roles.</p>\n")
      end

      it 'is null for an unknown slug or a category' do
        expect(entry('clients/unknown')).to be_nil
        expect(entry('clients')).to be_nil
      end
    end

    describe 'images' do
      let(:image_data) { "\x89PNG\r\n".b }

      before do
        # The image's controller finds the HMIS by the request's host, and a login is only for one host
        host! GraphqlHelpers::HMIS_HOSTNAME
        hmis_login(user)
        write_image('clients/images/form.png', image_data)
      end

      it 'are served from the URL in the body of an entry' do
        write_entry('clients/forms', title: 'Forms', body: '![The form](images/form.png)')

        image = Nokogiri::HTML.fragment(entry('clients/forms')['bodyHtml']).at_css('img')
        expect(image['src']).to eq('/hmis/kb_images/clients/images/form.png')
        get image['src']

        expect(response).to have_http_status(:ok)
        expect(response.media_type).to eq('image/png')
        expect(response.headers['Content-Disposition']).to start_with('inline')
        expect(response.body.b).to eq(image_data)
      end

      ['clients/images/missing.png', 'clients/photos.md', '..%2F..%2Fpublic/logo.png'].each do |path|
        it "are not found for #{path}" do
          get "/hmis/kb_images/#{path}"

          expect(response).to have_http_status(:not_found)
        end
      end

      it 'are refused before the HMIS goes live' do
        ds1.update!(hmis_go_live_at: 1.day.from_now)

        get '/hmis/kb_images/clients/images/form.png'

        expect(response).to have_http_status(:forbidden)
      end
    end

    it 'reads the entries once per query, and again for the next one' do
      query = '{ kbCategories { entries { bodyHtml } } kbTopic(topics: ["clients"]) { bodyHtml } }'

      run_query(query)
      expect(Kb::Library).to have_received(:new).once.with(portal: 'hmis')

      run_query(query)
      expect(Kb::Library).to have_received(:new).twice
    end
  end
end
