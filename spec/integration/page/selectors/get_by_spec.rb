require 'spec_helper'
# https://github.com/microsoft/playwright/blob/main/tests/page/selectors-get-by.spec.ts

RSpec.describe 'Page#getBy...' do
  it 'getByTestId should work' do
    with_page do |page|
      page.content = '<div><div data-testid="Hello">Hello world</div></div>'
      expect(page.get_by_test_id('Hello').text_content).to include('Hello world')
      expect(page.main_frame.get_by_test_id('Hello').text_content).to include('Hello world')
      expect(page.locator('div').get_by_test_id('Hello').text_content).to include('Hello world')
    end
  end

  it 'getByTestId should work with alias' do
    with_page do |page|
      page.content = '<div><div data-testid="Hello">Hello world</div></div>'
      expect(page.get_by_testid('Hello').text_content).to include('Hello world')
      expect(page.main_frame.get_by_testid('Hello').text_content).to include('Hello world')
      expect(page.locator('div').get_by_testid('Hello').text_content).to include('Hello world')
    end
  end

  it 'getByTestId with custom testId should work' do
    with_page do |page|
      begin
        page.content = '<div><div data-my-custom-testid="Hello">Hello world</div></div>'
        playwright.selectors.set_test_id_attribute('data-my-custom-testid')
        expect(page.get_by_test_id('Hello').text_content).to include('Hello world')
        expect(page.main_frame.get_by_test_id('Hello').text_content).to include('Hello world')
        expect(page.locator('div').get_by_test_id('Hello').text_content).to include('Hello world')
      ensure
        playwright.selectors.set_test_id_attribute('data-testid')
      end
    end
  end

  it 'getByTestId with comma-separated testIdAttributes should match any' do
    with_page do |page|
      begin
        page.content = <<~HTML
          <section>
            <div data-pw="Hello">first</div>
            <div data-ti="Hello">second</div>
            <div data-testid="Hello">third</div>
          </section>
        HTML
        playwright.selectors.set_test_id_attribute('data-pw,data-ti')
        expect(page.get_by_test_id('Hello').count).to eq(2)
        expect(page.get_by_test_id('Hello').all_text_contents).to eq(['first', 'second'])
        expect(page.main_frame.get_by_test_id('Hello').count).to eq(2)
        expect(page.locator('section').get_by_test_id('Hello').count).to eq(2)
      ensure
        playwright.selectors.set_test_id_attribute('data-testid')
      end
    end
  end

  it 'getByTestId should escape id' do
    with_page do |page|
      page.content = "<div><div data-testid='He\"llo'>Hello world</div></div>"
      expect(page.get_by_test_id('He"llo').text_content).to include('Hello world')
    end
  end

  it 'getByText should work' do
    with_page do |page|
      page.content = "<div>yo</div><div>ya</div><div>\nye  </div>"
      expect(page.get_by_text('ye').evaluate('el => el.outerHTML')).to eq("<div>\nye  </div>")
      expect(page.get_by_text(/ye/).evaluate('el => el.outerHTML')).to eq("<div>\nye  </div>")
      expect(page.get_by_text(/e/).evaluate('el => el.outerHTML')).to eq("<div>\nye  </div>")

      page.content = "<div> ye </div><div>ye</div>"
      expect(page.get_by_text('ye', exact: true).first.evaluate('el => el.outerHTML')).to eq('<div> ye </div>')

      page.content = "<div>Hello world</div><div>Hello</div>"
      expect(page.get_by_text('Hello', exact: true).first.evaluate('el => el.outerHTML')).to eq('<div>Hello</div>')
    end
  end

  it 'SE-077 getByLabel should work' do
    with_page do |page|
      page.content = "<div><label for=target>Name</label><input id=target type=text></div>"
      expect(page.get_by_text('Name').evaluate('el => el.nodeName')).to eq('LABEL')
      expect(page.get_by_label('Name').evaluate('el => el.nodeName')).to eq('INPUT')
      expect(page.main_frame.get_by_label('Name').evaluate('el => el.nodeName')).to eq('INPUT')
      expect(page.locator('div').get_by_label('Name').evaluate('el => el.nodeName')).to eq('INPUT')

      page.set_content(<<~HTML)
        <label for="city">City</label><my-field id="city" role="combobox">Pick one</my-field>
        <label>Street <my-field id="street" role="combobox">Pick one</my-field></label>
      HTML
      page.evaluate(<<~JS)
        () => customElements.define('my-field', class extends HTMLElement {
          static formAssociated = true;
          constructor() {
            super();
            this.attachInternals();
          }
        })
      JS
      expect(page.evaluate("() => [...document.querySelectorAll('label')].map(label => label.control?.id)")).to eq(%w[city street])
      %w[City Street].each do |name|
        ids = 'elements => elements.map(e => e.id)'
        expect(page.get_by_label(name).evaluate_all(ids)).to eq([name.downcase])
        expect(page.get_by_role('combobox', name: name, exact: true).evaluate_all(ids)).to eq([name.downcase])
      end
    end
  end

  it 'getByLabel should work with nested elements' do
    with_page do |page|
      page.content = "<label for=target>Last <span>Name</span></label><input id=target type=text>"

      expect(page.get_by_label('last name')['id']).to eq('target')
      expect(page.get_by_label('st na')['id']).to eq('target')
      expect(page.get_by_label('Name')['id']).to eq('target')
      expect(page.get_by_label('Last Name', exact: true)['id']).to eq('target')
      expect(page.get_by_label(/Last\s+name/i)['id']).to eq('target')

      expect(page.get_by_label('Last', exact: true).element_handles).to be_empty
      expect(page.get_by_label('last name', exact: true).element_handles).to be_empty
      expect(page.get_by_label('Name', exact: true).element_handles).to be_empty
      expect(page.get_by_label('what?').element_handles).to be_empty
      expect(page.get_by_label(/last name/).element_handles).to be_empty
    end
  end

  it 'getByPlaceholder should work' do
    with_page do |page|
      page.content = <<~HTML
      <div>
        <input placeholder='Hello'>
        <input placeholder='Hello World'>
      </div>
      HTML

      expect(page.get_by_placeholder('hello').count).to eq(2)
      expect(page.get_by_placeholder('Hello', exact: true).count).to eq(1)
      expect(page.get_by_placeholder(/wor/i).count).to eq(1)

      # Coverage
      expect(page.main_frame.get_by_placeholder('hello').count).to eq(2)
      expect(page.locator('div').get_by_placeholder('hello').count).to eq(2)
    end
  end

  it 'getByAltText should work' do
    with_page do |page|
      page.content = <<~HTML
      <div>
        <input alt='Hello'>
        <input alt='Hello World'>
      </div>
      HTML

      expect(page.get_by_alt_text('hello').count).to eq(2)
      expect(page.get_by_alt_text('Hello', exact: true).count).to eq(1)
      expect(page.get_by_alt_text(/wor/i).count).to eq(1)

      # Coverage
      expect(page.main_frame.get_by_alt_text('hello').count).to eq(2)
      expect(page.locator('div').get_by_alt_text('hello').count).to eq(2)
    end
  end

  it 'getByTitle should work' do
    with_page do |page|
      page.content = <<~HTML
      <div>
        <input title='Hello'>
        <input title='Hello World'>
      </div>
      HTML

      expect(page.get_by_title('hello').count).to eq(2)
      expect(page.get_by_title('Hello', exact: true).count).to eq(1)
      expect(page.get_by_title(/wor/i).count).to eq(1)

      # Coverage
      expect(page.main_frame.get_by_title('hello').count).to eq(2)
      expect(page.locator('div').get_by_title('hello').count).to eq(2)
    end
  end

  it 'getBy escaping' do
    with_page do |page|
      page.content = "<label id=label for=control>Hello my
wo\"rld</label><input id=control />"
      js = <<~JAVASCRIPT
      (input) => {
        input.setAttribute('placeholder', 'hello my\\nwo\"rld');
        input.setAttribute('title', 'hello my\\nwo\"rld');
        input.setAttribute('alt', 'hello my\\nwo\"rld');
      }
      JAVASCRIPT
      page.eval_on_selector('input', js)

      expect(page.get_by_text("hello my\nwo\"rld")['id']).to eq('label')
      expect(page.get_by_label("hello my\nwo\"rld")['id']).to eq('control')
      expect(page.get_by_placeholder("hello my\nwo\"rld")['id']).to eq('control')
      expect(page.get_by_alt_text("hello my\nwo\"rld")['id']).to eq('control')
      expect(page.get_by_title("hello my\nwo\"rld")['id']).to eq('control')

      page.content = "<label id=label for=control>Hello my
world</label><input id=control />"
      js = <<~JAVASCRIPT
      (input) => {
        input.setAttribute('placeholder', 'hello my\\nworld');
        input.setAttribute('title', 'hello my\\nworld');
        input.setAttribute('alt', 'hello my\\nworld');
      }
      JAVASCRIPT
      page.eval_on_selector('input', js)

      expect(page.get_by_text("hello my\nworld")['id']).to eq('label')
      expect(page.get_by_text("hello        my    world")['id']).to eq('label')
      expect(page.get_by_label("hello my\nworld")['id']).to eq('control')
      expect(page.get_by_placeholder("hello my\nworld")['id']).to eq('control')
      expect(page.get_by_alt_text("hello my\nworld")['id']).to eq('control')
      expect(page.get_by_title("hello my\nworld")['id']).to eq('control')

      page.content = '<div id=target title="my title">Text here</div>'
      expect(page.get_by_title('my title', exact: true).count).to eq(1)
      expect(page.get_by_title("my t\itle", exact: true).count).to eq(1)
      expect(page.get_by_title("my t\\itle", exact: true).count).to eq(0)
      expect(page.get_by_title("my t\\\itle", exact: true).count).to eq(0)
      expect(page.get_by_title("my t\\\\itle", exact: true).count).to eq(0)
    end
  end

  it 'getByRole escaping' do
    with_page do |page|
      page.content = <<~HTML
      <a href="https://playwright.dev">issues 123</a>
      <a href="https://playwright.dev">he llo 56</a>
      <button>Click me</button>
      HTML

      expect(page.get_by_role('button').evaluate_all('els => els.map(e => e.outerHTML)')).to contain_exactly(
        '<button>Click me</button>'
      )

      expect(page.get_by_role('link').evaluate_all('els => els.map(e => e.outerHTML)')).to contain_exactly(
        '<a href="https://playwright.dev">issues 123</a>',
        '<a href="https://playwright.dev">he llo 56</a>',
      )

      expect(page.get_by_role('link', name: 'issues 123').evaluate_all('els => els.map(e => e.outerHTML)')).to contain_exactly(
        '<a href="https://playwright.dev">issues 123</a>',
      )

      expect(page.get_by_role('link', name: 'sues').evaluate_all('els => els.map(e => e.outerHTML)')).to contain_exactly(
        '<a href="https://playwright.dev">issues 123</a>',
      )

      expect(page.get_by_role('link', name: "  he    \n  llo ").evaluate_all('els => els.map(e => e.outerHTML)')).to contain_exactly(
        '<a href="https://playwright.dev">he llo 56</a>',
      )

      expect(page.get_by_role('button', name: 'issues').evaluate_all('els => els.map(e => e.outerHTML)')).to be_empty
      expect(page.get_by_role('link', name: 'sues', exact: true).evaluate_all('els => els.map(e => e.outerHTML)')).to be_empty

      expect(page.get_by_role('link', name: "   he \n llo 56 ", exact: true).evaluate_all('els => els.map(e => e.outerHTML)')).to contain_exactly(
        '<a href="https://playwright.dev">he llo 56</a>',
      )
    end
  end

  # https://github.com/microsoft/playwright/blob/v1.60.0/tests/page/selectors-get-by.spec.ts
  it 'getByRole with description' do
    with_page do |page|
      page.content = <<~HTML
        <div role="alert" aria-label="Upload successful" aria-description="File doc-2025.pdf was uploaded successfully">Alert 1</div>
        <div role="alert" aria-label="Upload successful" aria-description="File report-2026.pdf was uploaded successfully">Alert 2</div>
        <div role="alert" aria-label="Invalid file" aria-description="File demo.doc has an invalid file format">Alert 3</div>
      HTML

      expect(page.get_by_role('alert', description: 'doc-2025').evaluate_all('els => els.map(e => e.textContent)')).to eq(['Alert 1'])
      expect(page.get_by_role('alert', description: 'report-2026').evaluate_all('els => els.map(e => e.textContent)')).to eq(['Alert 2'])
      expect(page.get_by_role('alert', name: 'Upload successful', description: 'doc-2025').evaluate_all('els => els.map(e => e.textContent)')).to eq(['Alert 1'])
      expect(page.get_by_role('alert', name: 'Upload successful', description: 'report-2026').evaluate_all('els => els.map(e => e.textContent)')).to eq(['Alert 2'])
      expect(page.get_by_role('alert', name: 'Invalid file', description: 'doc-2025').evaluate_all('els => els.map(e => e.textContent)')).to eq([])
      expect(page.get_by_role('alert', description: 'doc-2025', exact: true).evaluate_all('els => els.map(e => e.textContent)')).to eq([])
      expect(page.get_by_role('alert', description: 'File doc-2025.pdf was uploaded successfully', exact: true).evaluate_all('els => els.map(e => e.textContent)')).to eq(['Alert 1'])
      expect(page.get_by_role('alert', description: /report-\d+/).evaluate_all('els => els.map(e => e.textContent)')).to eq(['Alert 2'])
      expect(page.get_by_role('alert', description: /uploaded successfully$/).evaluate_all('els => els.map(e => e.textContent)')).to eq(['Alert 1', 'Alert 2'])
    end
  end

  it 'getByRole with description via aria-describedby' do
    with_page do |page|
      page.content = <<~HTML
        <button aria-describedby="desc1">Submit</button>
        <span id="desc1">Submits the form data</span>
        <button aria-describedby="desc2">Submit</button>
        <span id="desc2">Saves as draft</span>
      HTML

      expect(page.get_by_role('button', name: 'Submit', description: 'form data').evaluate_all('els => els.map(e => e.textContent)')).to eq(['Submit'])
      expect(page.get_by_role('button', name: 'Submit', description: 'draft').evaluate_all('els => els.map(e => e.textContent)')).to eq(['Submit'])
    end
  end

  it 'getByRole with description via title fallback' do
    with_page do |page|
      page.content = <<~HTML
        <button title="Submits the form">Submit</button>
        <button title="Resets the form">Reset</button>
      HTML

      expect(page.get_by_role('button', description: 'Submits').evaluate_all('els => els.map(e => e.textContent)')).to eq(['Submit'])
      expect(page.get_by_role('button', description: 'Resets').evaluate_all('els => els.map(e => e.textContent)')).to eq(['Reset'])
    end
  end

  it 'getByRole with description whitespace normalization' do
    with_page do |page|
      page.content = <<~HTML
        <div role="alert" aria-description="File  doc-2025.pdf   was uploaded   successfully">Alert</div>
      HTML

      expect(page.get_by_role('alert', description: "  doc-2025.pdf \n was  uploaded ").evaluate_all('els => els.map(e => e.textContent)')).to eq(['Alert'])
    end
  end
end
