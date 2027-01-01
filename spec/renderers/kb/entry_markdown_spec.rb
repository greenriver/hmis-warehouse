###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Kb::EntryMarkdown do
  def render(body, portals: ['warehouse'], portal: 'warehouse')
    entry = Kb::Entry.new(slug: 'a/b', title: 'A title', summary: 'A summary', body: body, portals: portals)
    described_class.render(
      entry,
      slugs: ['a/b', 'a/c', 'd/e/f'],
      image_paths: ['a/images/form.png', 'd/photo.jpg'],
      portal: portal,
    )
  end

  def links(html)
    Nokogiri::HTML.fragment(html).css('a').map { |link| [link['href'], link.text] }
  end

  it 'points relative links at the /kb pages of entries' do
    html = render("[Sibling](c.md), [other](../d/e/f.md) and [reference][1]\n\n[1]: ./c.md")

    expect(html).to be_html_safe
    expect(links(html)).to eq([['/kb/a/c', 'Sibling'], ['/kb/d/e/f', 'other'], ['/kb/a/c', 'reference']])
  end

  it 'keeps external links, their titles and formatted link text' do
    html = render('[**HUD** & co](https://example.com/x?a=1&b=2#part "A \"title\""), [email](mailto:a@example.com), https://example.org')

    expect(links(html)).to eq(
      [
        ['https://example.com/x?a=1&b=2#part', 'HUD & co'],
        ['mailto:a@example.com', 'email'],
        ['https://example.org', 'https://example.org'],
      ],
    )
    expect(html).to include('<strong>HUD</strong> &amp; co')
    expect(Nokogiri::HTML.fragment(html).at_css('a')['title']).to include('title')
  end

  ['warehouse', 'hmis'].each do |portal|
    context "when the reader is in #{portal}" do
      [
        'javascript:alert(1)',
        'JavaScript:alert(1)',
        'javascript:alert(1)//x.md',
        'data:text/html,x',
        'missing.md',
        '../../kb/a/c.md',
        'c.md#heading',
        '/kb/a/c',
        '//example.com/a/c.md',
        '//example.com/clients',
        '/\\example.com',
      ].each do |target|
        it "shows a link to #{target} as text" do
          html = render("[x](#{target})", portal: portal)

          expect(links(html)).to eq([])
          expect(Nokogiri::HTML.fragment(html).text).to include("[x](#{target})")
        end
      end

      it 'shows an unsafe autolink as text' do
        expect(links(render('<javascript:alert(1)>', portal: portal))).to eq([])
      end
    end
  end

  it 'links to warehouse pages only from an entry that is just for the warehouse' do
    body = '[Roles](/admin/roles)'

    expect(links(render(body))).to eq([['/admin/roles', 'Roles']])
    expect(links(render(body, portals: ['warehouse', 'hmis']))).to eq([])
    expect(links(render(body, portals: ['hmis']))).to eq([])
  end

  it 'never links to warehouse pages in HMIS, whatever apps the entry is for' do
    [['warehouse'], ['warehouse', 'hmis'], ['hmis']].each do |portals|
      html = render('See [Roles](/admin/roles).', portals: portals, portal: 'hmis')

      expect(html).to eq("<p>See Roles.</p>\n")
    end
  end

  it 'keeps formatting and escapes HTML in the text of a warehouse page link that is not allowed' do
    html = render('[**Roles** <img src=x> & co](/admin/roles "Title")', portal: 'hmis')
    page = Nokogiri::HTML.fragment(html)

    expect(page.css('a, img')).to be_empty
    expect(page.at_css('strong').text).to eq('Roles')
    expect(page.text.strip).to eq('Roles <img src=x> & co')
  end

  it 'links to other entries and external addresses in HMIS' do
    html = render('[C](c.md) [HUD](https://example.com)', portals: ['hmis'], portal: 'hmis')

    expect(links(html)).to eq([['/kb/a/c', 'C'], ['https://example.com', 'HUD']])
  end

  it 'needs to know which app the reader is in' do
    entry = Kb::Entry.new(slug: 'a/b', title: 'A title', summary: 'A summary', body: 'Text')

    expect { described_class.render(entry, slugs: [], image_paths: []) }.to raise_error(ArgumentError, /portal/)
  end

  it 'escapes raw HTML, including inside link text and targets' do
    html = render(%{<script>x</script> [<img src=x>](c.md) [y](<https://example.com/"onclick="x>)})
    page = Nokogiri::HTML.fragment(html)

    expect(page.css('script, img, [onclick]')).to be_empty
    expect(page.text).to include('<script>x</script>', '<img src=x>')
  end

  it 'gives tables the class that styles them, with links and escaped HTML in their cells' do
    html = render("| Name | Link |\n|---|---|\n| <b>x</b> | [C](c.md) |")
    table = Nokogiri::HTML.fragment(html).at_css('table.table')

    expect(table.css('thead th').map(&:text)).to eq(['Name', 'Link'])
    expect(table.css('tbody td').map(&:text)).to eq(['<b>x</b>', 'C'])
    expect(links(html)).to eq([['/kb/a/c', 'C']])
  end

  describe 'images' do
    def images(html)
      Nokogiri::HTML.fragment(html).css('img')
    end

    it 'points relative paths at the URLs of images in kb/' do
      html = render("![The form](images/form.png \"A title\")\n\n1. Step\n\n   ![A photo](../d/photo.jpg)")

      expect(images(html).map { |image| [image['src'], image['alt'], image['title']] }).to eq(
        [
          ['/kb/a/images/form.png', 'The form', 'A title'],
          ['/kb/d/photo.jpg', 'A photo', nil],
        ],
      )
    end

    it 'escapes the description and title' do
      html = render(%q{![x" onerror="alert(1) <b>](images/form.png 'y" onload="alert(1)')})
      image = images(html).sole

      expect(image.attributes.keys).to contain_exactly('src', 'alt', 'title')
      expect(image['alt']).to eq('x" onerror="alert(1) <b>')
      expect(image['title']).to eq('y" onload="alert(1)')
    end

    [
      'images/missing.png',
      '../../kb/a/images/form.png',
      '/kb/a/images/form.png',
      'https://example.com/form.png',
      '//example.com/form.png',
      'javascript:alert(1)',
      'data:image/png;base64,x',
    ].each do |target|
      it "does not show an image from #{target}" do
        html = render("![x](#{target})")

        expect(images(html)).to be_empty
        expect(Nokogiri::HTML.fragment(html).text).to include("[x](#{target})")
      end
    end
  end

  describe 'callouts' do
    def callout(html)
      Nokogiri::HTML.fragment(html).at_css('.kb-callout')
    end

    it 'shows a quote with a marker as a callout, with links and escaped HTML' do
      html = render("> [!WARNING]\n> See [C](c.md) <b>x</b>.\n>\n> - One\n\nAfter")

      expect(callout(html)['class']).to eq('kb-callout kb-callout--warning')
      expect(callout(html).css('p').map(&:text)).to eq(['Warning', 'See C <b>x</b>.'])
      expect(callout(html).css('li').map(&:text)).to eq(['One'])
      expect(links(html)).to eq([['/kb/a/c', 'C']])
      expect(callout(html).text).not_to include('After')
    end

    it 'accepts a blank line after the marker' do
      html = render("> [!NOTE]\n>\n> Text")

      expect(callout(html)['class']).to eq('kb-callout kb-callout--note')
      expect(callout(html).css('p').map(&:text)).to eq(['Note', 'Text'])
    end

    ['Just a quote', "[!OTHER]\n> Text", '[!NOTE] Same line'].each do |quote|
      it "shows #{quote.inspect} as an ordinary quote" do
        html = render("> #{quote}")

        expect(callout(html)).to be_nil
        expect(Nokogiri::HTML.fragment(html).css('blockquote')).to be_one
      end
    end
  end
end
