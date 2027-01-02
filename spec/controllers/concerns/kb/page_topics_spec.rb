###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Kb::PageTopics do
  # A misspelled topic would silently suggest nothing.
  # Reads the source because topics are set while handling a request. Topics that aren't string
  # literals can't be checked here.
  describe 'topics named in the source' do
    # Every string literal passed to add_kb_page_topics
    def controller_topics(source)
      calls = []
      each_node(Prism.parse(source).value) do |node|
        calls << node if node.is_a?(Prism::CallNode) && node.name == :add_kb_page_topics
      end
      calls.filter_map(&:arguments).flat_map { |arguments| string_literals(arguments) }
    end

    def each_node(node, &block)
      yield node
      node.compact_child_nodes.each { |child| each_node(child, &block) }
    end

    # Skips strings passed to other methods, such as the key in params['id']
    def string_literals(node)
      return [node.unescaped] if node.is_a?(Prism::StringNode)
      return [] if node.is_a?(Prism::CallNode)

      node.compact_child_nodes.flat_map { |child| string_literals(child) }
    end

    def topics_by_file(glob)
      Dir.glob(glob, base: Rails.root).index_with { |path| yield Rails.root.join(path).read }
    end

    it 'each match an entry for the warehouse, whether or not its features are on' do
      from_controllers = topics_by_file('{app,drivers/*/app}/controllers/**/*.rb') { |source| controller_topics(source) }

      # Guards against the search finding nothing
      expect(from_controllers.values.flatten).to include('hmis-csv-upload', 'duplicate-clients')

      # The warehouse serves all of these pages, including HMIS Admin
      visibility = Kb::Visibility.new(portal: 'warehouse')
      all_entries = Kb::Library.new(portal: 'warehouse').all
      warehouse_entries = all_entries.select { |entry| visibility.for_app?(entry) }
      covered_topics = warehouse_entries.flat_map(&:topics)
      messages = from_controllers.flat_map do |path, topics|
        unmatched = topics - covered_topics
        unmatched.map { |topic| "#{path}: no entry in kb/ for the warehouse covers `#{topic}`" }
      end

      expect(messages).to be_empty, messages.join("\n")
    end

    it 'finds every literal in add_kb_page_topics calls' do
      source = <<~RUBY
        before_action -> { add_kb_page_topics('one', "two") }, only: 'index'
        # add_kb_page_topics('commented')
        def show
          add_kb_page_topics(
            'three', # more specific
            topic_for(params['id']),
            'four',
          )
          add_kb_page_topics 'five',
                             'six'
          add_kb_page_topics(*topics)
        end
      RUBY

      expect(controller_topics(source)).to eq(['one', 'two', 'three', 'four', 'five', 'six'])
    end
  end

  describe '#add_kb_page_topics', type: :controller do
    parent = Class.new(ApplicationController) do
      # RSpec builds the test's route from the parent's name
      def self.name
        'ParentController'
      end

      skip_before_action :authenticate_user!
      before_action -> { add_kb_page_topics('parent', 'general') }, except: :new
    end

    controller(parent) do
      before_action -> { add_kb_page_topics('child') }, only: :edit

      def index
        render json: kb_page_topics
      end

      def show
        add_kb_page_topics('first', 'second')
        add_kb_page_topics('third', 'general', 'third')
        render json: kb_page_topics
      end

      def new
        render json: kb_page_topics
      end

      def edit
        render json: kb_page_topics
      end
    end

    it 'is empty when nothing adds a topic' do
      get :new
      expect(response.parsed_body).to eq([])
    end

    it 'keeps the order of several topics in one call' do
      get :index
      expect(response.parsed_body).to eq(['parent', 'general'])
    end

    it 'puts later calls first and removes duplicates' do
      get :show, params: { id: 1 }
      expect(response.parsed_body).to eq(['third', 'general', 'first', 'second', 'parent'])
    end

    it "puts a subclass's topics ahead of its parent's" do
      get :edit, params: { id: 1 }
      expect(response.parsed_body).to eq(['child', 'parent', 'general'])
    end
  end
end
