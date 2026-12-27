require 'spec_helper'
# https://github.com/microsoft/playwright/blob/main/tests/page/page-aria-snapshot.spec.ts
require "playwright/test"

# https://github.com/microsoft/playwright/blob/v1.65.1/tests/page/page-aria-snapshot.spec.ts
RSpec.describe 'ariaSnapshot' do
  include Playwright::Test::Matchers

  def unshift(snapshot)
    lines = snapshot.split("\n")
    whitespace_prefix_length = 100
    lines.each do |line|
      next if line.strip.length.zero?

      match = line.match(/^(\s*)/)
      if match && match[1].length < whitespace_prefix_length
        whitespace_prefix_length = match[1].length
      end
    end
    lines.select { |t| t.strip.length.positive? }.map { |line| line[whitespace_prefix_length..] }.join("\n")
  end

  def check_and_match_snapshot(locator, snapshot)
    expect(locator.aria_snapshot).to eq(unshift(snapshot))
    expect(locator).to match_aria_snapshot(snapshot)
  end

  def failure_message
    yield
    raise 'Expected assertion to fail'
  rescue RSpec::Expectations::ExpectationNotMetError => err
    err.message
  end

  it 'AR-173 should snapshot option and optgroup with label attribute' do
    with_page do |page|
      page.set_content(<<~HTML)
        <select size=3>
          <optgroup label="Sizes">
            <option label="Small">S - small size</option>
            <option label="">Medium</option>
            <option>Large</option>
          </optgroup>
        </select>
      HTML
      check_and_match_snapshot(page.locator('body'), <<~YAML)
        - listbox:
          - group "Sizes":
            - option "Small"
            - option "Medium"
            - option "Large"
      YAML
    end
  end

  it 'should snapshot' do
    with_page do |page|
      page.content = '<h1>title</h1>'
      check_and_match_snapshot(page.locator('body'), <<-SNAPSHOT)
        - heading "title" [level=1]
      SNAPSHOT
    end
  end

  # https://github.com/microsoft/playwright/blob/release-1.60/tests/page/to-match-aria-snapshot.spec.ts
  it 'should match page' do
    with_page do |page|
      page.content = '<h1>title</h1>'
      expect(page).to match_aria_snapshot(<<~SNAPSHOT)
        - heading "title"
      SNAPSHOT
    end
  end

  it 'should match page complex' do
    with_page do |page|
      page.content = <<~HTML
        <h1>Microsoft</h1>
        <div>Open source projects and samples from Microsoft</div>
        <ul>
          <li>
            <a href="about:blank">Playwright</a>
          </li>
        </ul>
      HTML

      expect(page).to match_aria_snapshot(<<~SNAPSHOT)
        - heading "Microsoft"
        - text: Open source projects and samples from Microsoft
        - list:
          - listitem:
            - link "Playwright"
      SNAPSHOT
    end
  end

  it 'should match page with not' do
    with_page do |page|
      page.content = '<h1>title</h1>'
      expect(page).not_to match_aria_snapshot(<<~SNAPSHOT)
        - heading "wrong"
      SNAPSHOT
    end
  end

  it 'should fail page with timeout' do
    with_page do |page|
      page.content = '<h1>title</h1>'

      expect {
        expect(page).to match_aria_snapshot(<<~SNAPSHOT, timeout: 2000)
          - heading "wrong"
        SNAPSHOT
      }.to raise_error(RSpec::Expectations::ExpectationNotMetError) { |error|
        expect(error.message).to include('Page expected to match Aria snapshot')
        expect(error.message).to include('Expect "to_match_aria_snapshot" with timeout 2000ms')
        expect(error.message).not_to include('Locator')
      }
    end
  end

  # https://github.com/microsoft/playwright/blob/v1.60.0/tests/page/page-aria-snapshot.spec.ts
  it 'should snapshot with box from page' do
    with_page do |page|
      page.content = <<~HTML
        <button style="position:absolute;left:100px;top:50px;width:80px;height:40px;margin:0;padding:0;border:0;">click</button>
      HTML

      expect(page.aria_snapshot(boxes: true)).to eq('- button "click" [box=100,50,80,40]')
    end
  end

  it 'should snapshot with box from locator' do
    with_page do |page|
      page.content = <<~HTML
        <div style="position:absolute;left:10px;top:20px;width:200px;height:100px;">
          <button style="position:absolute;left:5px;top:5px;width:60px;height:30px;margin:0;padding:0;border:0;">ok</button>
        </div>
      HTML

      expect(page.locator('div').aria_snapshot(boxes: true)).to eq('- button "ok" [box=15,25,60,30]')
    end
  end

  it 'should not include box when option is omitted' do
    with_page do |page|
      page.content = '<button>click</button>'

      expect(page.aria_snapshot).not_to match(/\[box=/)
    end
  end

  it 'should snapshot list' do
    with_page do |page|
      page.content = <<~HTML
      <h1>title</h1>
      <h1>title 2</h1>
      HTML
      check_and_match_snapshot(page.locator('body'), <<-SNAPSHOT)
        - heading "title" [level=1]
        - heading "title 2" [level=1]
      SNAPSHOT
    end
  end

  it 'should snapshot list with accessible name' do
    with_page do |page|
      page.content = <<~HTML
      <ul aria-label="my list">
        <li>one</li>
        <li>two</li>
      </ul>
      HTML
      check_and_match_snapshot(page.locator('body'), <<-SNAPSHOT)
        - list "my list":
          - listitem: one
          - listitem: two
      SNAPSHOT
    end
  end

  it 'should snapshot complex' do
    with_page do |page|
      page.content = <<~HTML
      <ul>
        <li>
          <a href='about:blank'>link</a>
        </li>
      </ul>
      HTML
      check_and_match_snapshot(page.locator('body'), <<-SNAPSHOT)
        - list:
          - listitem:
            - link "link":
              - /url: about:blank
      SNAPSHOT
    end
  end

  it 'should allow text nodes' do
    with_page do |page|
      page.content = <<~HTML
      <h1>Microsoft</h1>
      <div>Open source projects and samples from Microsoft</div>
      HTML
      check_and_match_snapshot(page.locator('body'), <<-SNAPSHOT)
        - heading "Microsoft" [level=1]
        - text: Open source projects and samples from Microsoft
      SNAPSHOT
    end
  end

  it 'should snapshot details visibility' do
    with_page do |page|
      page.content = <<~HTML
      <details>
        <summary>Summary</summary>
        <div>Details</div>
      </details>
      HTML
      check_and_match_snapshot(page.locator('body'), <<-SNAPSHOT)
        - group: Summary
      SNAPSHOT
    end
  end

  it 'AR-008 should not snapshot text directly inside closed details', annotation: { type: 'issue', description: 'https://github.com/microsoft/playwright/issues/43019' } do
    with_page do |page|
      page.content = <<~HTML
        <details>
          <summary>Summary</summary>
          Details
        </details>
      HTML

      check_and_match_snapshot(page.locator('body'), <<~SNAPSHOT)
        - group: Summary
      SNAPSHOT

      page.eval_on_selector('details', 'details => details.open = true')
      check_and_match_snapshot(page.locator('body'), <<~SNAPSHOT)
        - group: Summary Details
      SNAPSHOT
    end
  end

  it 'AR-009 should not snapshot text that is not assigned to a slot', annotation: { type: 'issue', description: 'https://github.com/microsoft/playwright/issues/43019' } do
    with_page do |page|
      page.content = <<~HTML
        <div role=button>Light</div>
        <script>
          document.querySelector('div').attachShadow({ mode: 'open' }).innerHTML = '<p>Shadow</p>';
        </script>
      HTML

      check_and_match_snapshot(page.locator('body'), <<~SNAPSHOT)
        - button "Shadow":
          - paragraph: Shadow
      SNAPSHOT
      expect(page.get_by_role('button', name: 'Shadow', exact: true)).to be_visible
    end
  end

  it 'should snapshot integration' do
    with_page do |page|
      page.content = <<~HTML
      <h1>Microsoft</h1>
      <div>Open source projects and samples from Microsoft</div>
      <ul>
        <li>
          <details>
            <summary>
              Verified
            </summary>
            <div>
              <div>
                <p>
                  We've verified that the organization <strong>microsoft</strong> controls the domain:
                </p>
                <ul>
                  <li class="mb-1">
                    <strong>opensource.microsoft.com</strong>
                  </li>
                </ul>
                <div>
                  <a href="about: blank">Learn more about verified organizations</a>
                </div>
              </div>
            </div>
          </details>
        </li>
        <li>
          <a href="about:blank">
            <summary title="Label: GitHub Sponsor">Sponsor</summary>
          </a>
        </li>
      </ul>
      HTML
      check_and_match_snapshot(page.locator('body'), <<-SNAPSHOT)
        - heading "Microsoft" [level=1]
        - text: Open source projects and samples from Microsoft
        - list:
          - listitem:
            - group: Verified
          - listitem:
            - link "Sponsor":
              - /url: about:blank
      SNAPSHOT
    end
  end

  it 'should support multiline text' do
    with_page do |page|
      page.content = <<~HTML
      <p>
        Line 1
        Line 2
        Line 3
      </p>
      HTML
      check_and_match_snapshot(page.locator('body'), <<-SNAPSHOT)
        - paragraph: Line 1 Line 2 Line 3
      SNAPSHOT
      expect(page.locator('body')).to match_aria_snapshot(<<~SNAPSHOT)
        - paragraph: |
              Line 1
              Line 2
              Line 3
      SNAPSHOT
    end
  end

  it 'should concatenate span text' do
    with_page do |page|
      page.content = <<~HTML
      <span>One</span> <span>Two</span> <span>Three</span>
      HTML
      check_and_match_snapshot(page.locator('body'), <<-SNAPSHOT)
        - text: One Two Three
      SNAPSHOT
    end
  end

  it 'should concatenate span text 2' do
    with_page do |page|
      page.content = <<~HTML
      <span>One </span><span>Two </span><span>Three</span>
      HTML
      check_and_match_snapshot(page.locator('body'), <<-SNAPSHOT)
        - text: One Two Three
      SNAPSHOT
    end
  end

  it 'should concatenate div text with spaces' do
    with_page do |page|
      page.content = <<~HTML
      <div>One</div><div>Two</div><div>Three</div>
      HTML
      check_and_match_snapshot(page.locator('body'), <<-SNAPSHOT)
        - text: One Two Three
      SNAPSHOT
    end
  end

  it 'should include pseudo in text' do
    with_page do |page|
      page.content = <<~HTML
        <style>
          span:before {
            content: 'world';
          }
          div:after {
            content: 'bye';
          }
        </style>
        <a href="about:blank">
          <span>hello</span>
          <div>hello</div>
        </a>
      HTML

      check_and_match_snapshot(page.locator('body'), <<-SNAPSHOT)
        - link "worldhello hellobye":
          - /url: about:blank
      SNAPSHOT
    end
  end

  it 'should not include hidden pseudo in text' do
    with_page do |page|
      page.content = <<~HTML
        <style>
          span:before {
            content: 'world';
            display: none;
          }
          div:after {
            content: 'bye';
            visibility: hidden;
          }
        </style>
        <a href="about:blank">
          <span>hello</span>
          <div>hello</div>
        </a>
      HTML

      check_and_match_snapshot(page.locator('body'), <<-SNAPSHOT)
        - link "hello hello":
          - /url: about:blank
      SNAPSHOT
    end
  end

  it 'should include new line for block pseudo' do
    with_page do |page|
      page.content = <<~HTML
        <style>
          span:before {
            content: 'world';
            display: block;
          }
          div:after {
            content: 'bye';
            display: block;
          }
        </style>
        <a href="about:blank">
          <span>hello</span>
          <div>hello</div>
        </a>
      HTML

      check_and_match_snapshot(page.locator('body'), <<-SNAPSHOT)
        - link "world hello hello bye":
          - /url: about:blank
      SNAPSHOT
    end
  end

  it 'should work with slots' do
    with_page do |page|
      # Text "foo" is assigned to the slot, should not be used twice.
      page.content = <<~HTML
        <button><div>foo</div></button>
        <script>
          (() => {
            const container = document.querySelector('div');
            const shadow = container.attachShadow({ mode: 'open' });
            const slot = document.createElement('slot');
            shadow.appendChild(slot);
          })();
        </script>
      HTML
      check_and_match_snapshot(page.locator('body'), <<-SNAPSHOT)
        - button "foo"
      SNAPSHOT

      # Text "foo" is assigned to the slot, should be used instead of slot content.
      page.content = <<~HTML
        <div>foo</div>
        <script>
          (() => {
            const container = document.querySelector('div');
            const shadow = container.attachShadow({ mode: 'open' });
            const button = document.createElement('button');
            shadow.appendChild(button);
            const slot = document.createElement('slot');
            button.appendChild(slot);
            const span = document.createElement('span');
            span.textContent = 'pre';
            slot.appendChild(span);
          })();
        </script>
      HTML
      check_and_match_snapshot(page.locator('body'), <<-SNAPSHOT)
        - button "foo"
      SNAPSHOT

      # Nothing is assigned to the slot, should use slot content.
      page.content = <<~HTML
        <div></div>
        <script>
          (() => {
            const container = document.querySelector('div');
            const shadow = container.attachShadow({ mode: 'open' });
            const button = document.createElement('button');
            shadow.appendChild(button);
            const slot = document.createElement('slot');
            button.appendChild(slot);
            const span = document.createElement('span');
            span.textContent = 'pre';
            slot.appendChild(span);
          })();
        </script>
      HTML
      check_and_match_snapshot(page.locator('body'), <<-SNAPSHOT)
        - button "pre"
      SNAPSHOT
    end
  end


  it 'should snapshot inner text' do
    with_page do |page|
      page.content = <<~HTML
        <div role="listitem">
          <div>
            <div>
              <span title="a.test.ts">a.test.ts</span>
            </div>
            <div>
              <button title="Run"></button>
              <button title="Show source"></button>
              <button title="Watch"></button>
            </div>
          </div>
        </div>
        <div role="listitem">
          <div>
            <div>
              <span title="snapshot">snapshot</span>
            </div>
            <div class="ui-mode-list-item-time">30ms</div>
            <div>
              <button title="Run"></button>
              <button title="Show source"></button>
              <button title="Watch"></button>
            </div>
          </div>
        </div>
      HTML

      check_and_match_snapshot(page.locator('body'), <<-SNAPSHOT)
        - listitem:
          - text: a.test.ts
          - button "Run"
          - button "Show source"
          - button "Watch"
        - listitem:
          - text: snapshot 30ms
          - button "Run"
          - button "Show source"
          - button "Watch"
      SNAPSHOT
    end
  end

  it 'should include pseudo codepoints', sinatra: true do
    with_page do |page|
      page.goto(server_empty_page)
      page.content = <<~HTML
        <link href="codicon.css" rel="stylesheet" />
        <p class='codicon codicon-check'>hello</p>
      HTML

      check_and_match_snapshot(page.locator('body'), <<-SNAPSHOT)
        - paragraph: \ueab2hello
      SNAPSHOT
    end
  end

  it 'check aria-hidden text' do
    with_page do |page|
      page.content = <<~HTML
      <p>
        <span>hello</span>
        <span aria-hidden="true">world</span>
      </p>
      HTML
      check_and_match_snapshot(page.locator('body'), <<-SNAPSHOT)
        - paragraph: hello
      SNAPSHOT
    end
  end

  it 'should ignore presentation and none roles' do
    with_page do |page|
      page.content = <<~HTML
      <ul>
        <li role='presentation'>hello</li>
        <li role='none'>world</li>
      </ul>
      HTML
      check_and_match_snapshot(page.locator('body'), <<-SNAPSHOT)
        - list: hello world
      SNAPSHOT
    end
  end

  it 'should treat input value as text in templates, but not for checkbox/radio/file' do
    with_page do |page|
      page.content = <<~HTML
        <input value='hello world'>
        <input type=file>
        <input type=checkbox checked>
        <input type=radio checked>
      HTML

      check_and_match_snapshot(page.locator('body'), <<-SNAPSHOT)
        - textbox: hello world
        - button "Choose File"
        - checkbox [checked]
        - radio [checked]
      SNAPSHOT
    end
  end

  it 'should not use on as checkbox value' do
    with_page do |page|
      page.content = <<~HTML
        <input type='checkbox'>
        <input type='radio'>
      HTML

      check_and_match_snapshot(page.locator('body'), <<-SNAPSHOT)
        - checkbox
        - radio
      SNAPSHOT
    end
  end

  it 'invalid attribute', annotation: { type: 'issue', description: 'https://github.com/microsoft/playwright/issues/34839' } do
    with_page do |page|
      page.content = <<~HTML
        <input type="text" aria-label="Email" aria-invalid="true" value="not-an-email">
        <input type="text" aria-label="Name" value="Alice">
      HTML

      expect(page).to match_aria_snapshot(<<~SNAPSHOT)
        - textbox "Email" [invalid]: not-an-email
        - textbox "Name": Alice
      SNAPSHOT

      expect(page).to match_aria_snapshot(<<~SNAPSHOT)
        - textbox "Email" [invalid=true]: not-an-email
        - textbox "Name" [invalid=false]: Alice
      SNAPSHOT

      page.content = <<~HTML
        <input type="text" aria-label="Bio" aria-invalid="grammar">
        <input type="text" aria-label="Note" aria-invalid="spelling">
      HTML
      expect(page).to match_aria_snapshot(<<~SNAPSHOT)
        - textbox "Bio" [invalid=grammar]
        - textbox "Note" [invalid=spelling]
      SNAPSHOT

      message = failure_message do
        expect(page).to match_aria_snapshot(<<~SNAPSHOT, timeout: 1)
          - textbox "Bio" [invalid]
        SNAPSHOT
      end
      expect(message).to include('[invalid=grammar]')

      page.content = '<input type="text" aria-label="Zip" aria-invalid="garbage">'
      expect(page).to match_aria_snapshot(<<~SNAPSHOT)
        - textbox "Zip" [invalid]
      SNAPSHOT
    end
  end

  it 'should respect aria-owns' do
    with_page do |page|
      page.content = <<~HTML
        <a href='about:blank' aria-owns='input p'>
          <div role='region'>Link 1</div>
        </a>
        <a href='about:blank' aria-owns='input p'>
          <div role='region'>Link 2</div>
        </a>
        <input id='input' value='Value'>
        <p id='p'>Paragraph</p>
      HTML

      # - Different from Chrome DevTools which attributes ownership to the last element.
      # - CDT also does not include non-owned children in accessible name.
      # - Disregarding these as aria-owns can't suggest multiple parts by spec.
      check_and_match_snapshot(page.locator('body'), <<-SNAPSHOT)
        - link "Link 1 Value Paragraph":
          - /url: about:blank
          - region: Link 1
          - textbox: Value
          - paragraph: Paragraph
        - link "Link 2 Value Paragraph":
          - /url: about:blank
          - region: Link 2
      SNAPSHOT
    end
  end

  it 'should be ok with circular ownership' do
    with_page do |page|
      page.content = <<~HTML
      <a href='about:blank' id='parent'>
        <div role='region' aria-owns='parent'>Hello</div>
      </a>
      HTML
      check_and_match_snapshot(page.locator('body'), <<-SNAPSHOT)
        - link "Hello":
          - /url: about:blank
          - region: Hello
      SNAPSHOT
    end
  end

  it 'should escape yaml text in text nodes' do
    with_page do |page|
      page.content = <<~HTML
      <details>
        <summary>one: <a href="#">link1</a> "two <a href="#">link2</a> 'three <a href="#">link3</a> \`four</summary>
      </details>
      <ul>
        <a href="#">one</a>,<a href="#">two</a>
        (<a href="#">three</a>)
        {<a href="#">four</a>}
        [<a href="#">five</a>]
      </ul>
      HTML
      check_and_match_snapshot(page.locator('body'), <<-SNAPSHOT)
      - group:
        - text: "one:"
        - link "link1":
          - /url: "#"
        - text: "\\\"two"
        - link "link2":
          - /url: "#"
        - text: "'three"
        - link "link3":
          - /url: "#"
        - text: "\`four"
      - list:
        - link "one":
          - /url: "#"
        - text: ","
        - link "two":
          - /url: "#"
        - text: (
        - link "three":
          - /url: "#"
        - text: ") {"
        - link "four":
          - /url: "#"
        - text: "} ["
        - link "five":
          - /url: "#"
        - text: "]"
      SNAPSHOT
    end
  end

  it 'should normalize whitespace' do
    with_page do |page|
      page.content = <<~HTML
        <details>
          <summary> one  \n two <a href="#"> link &nbsp;\n  1 </a> </summary>
        </details>
        <input value='  hello   &nbsp; world '>
        <button>hello\u00ad\u200bworld</button>
      HTML

      check_and_match_snapshot(page.locator('body'), <<-SNAPSHOT)
        - group:
          - text: one two
          - link "link 1":
            - /url: "#"
        - textbox: hello world
        - button "helloworld"
      SNAPSHOT

      # Weird whitespace in the template should be normalized.
      expect(page.locator('body')).to match_aria_snapshot(<<~SNAPSHOT)
        - group:
          - text: |
              one
              two
          - link "  link     1 ":
            - /url: "#"
        - textbox:        hello  world
        - button "he\u00adlloworld\u200b"
      SNAPSHOT
    end
  end

  it 'should handle long strings' do
    with_page do |page|
      s = 'a' * 10000
      page.content = <<~HTML
      <a href='about:blank'>
        <div role='region'>#{s}</div>
      </a>
      HTML
      check_and_match_snapshot(page.locator('body'), <<-SNAPSHOT)
        - link:
          - /url: about:blank
          - region: #{s}
      SNAPSHOT
    end
  end

  it 'should escape special yaml characters' do
    with_page do |page|
      page.content = <<~HTML
      <a href="#">@hello</a>@hello
      <a href="#">]hello</a>]hello
      <a href="#">hello\n</a>
      hello\n<a href="#">\n hello</a>\n hello
      <a href="#">#hello</a>#hello
      HTML
      check_and_match_snapshot(page.locator('body'), <<-SNAPSHOT)
        - link "@hello":
          - /url: "#"
        - text: "@hello"
        - link "]hello":
          - /url: "#"
        - text: "]hello"
        - link "hello":
          - /url: "#"
        - text: hello
        - link "hello":
          - /url: "#"
        - text: hello
        - link "#hello":
          - /url: "#"
        - text: "#hello"
      SNAPSHOT
    end
  end

  it 'AR-031 should escape special yaml values', annotation: { type: 'issue', description: 'https://github.com/microsoft/playwright/issues/43451' } do
    with_page do |page|
      page.content = <<~HTML
      <a href="#">true</a>False
      <a href="#">NO</a>yes
      <a href="#">y</a>N
      <a href="#">on</a>Off
      <a href="#">null</a>NULL
      <a href="#">123</a>123
      <a href="#">-1.2</a>-1.2
      <a href="#">-</a>-
      <a href="#">~</a>~
      <a href="#">.inf</a>.NaN
      <input type=text value="555">
      HTML

      check_and_match_snapshot(page.locator('body'), <<-SNAPSHOT)
        - link "true":
          - /url: "#"
        - text: "False"
        - link "NO":
          - /url: "#"
        - text: "yes"
        - link "y":
          - /url: "#"
        - text: "N"
        - link "on":
          - /url: "#"
        - text: "Off"
        - link "null":
          - /url: "#"
        - text: "NULL"
        - link "123":
          - /url: "#"
        - text: "123"
        - link "-1.2":
          - /url: "#"
        - text: "-1.2"
        - link "-":
          - /url: "#"
        - text: "-"
        - link "~":
          - /url: "#"
        - text: "~"
        - link ".inf":
          - /url: "#"
        - text: ".NaN"
        - textbox: "555"
      SNAPSHOT
    end
  end

  it 'should not report textarea textContent' do
    with_page do |page|
      page.content = '<textarea>Before</textarea>'
      check_and_match_snapshot(page.locator('body'), <<~SNAPSHOT)
        - textbox: Before
      SNAPSHOT

      page.evaluate("() => { document.querySelector('textarea').value = 'After'; }")
      check_and_match_snapshot(page.locator('body'), <<~SNAPSHOT)
        - textbox: After
      SNAPSHOT
    end
  end

  it 'should not show visible children of hidden elements', annotation: { type: 'issue', description: 'https://github.com/microsoft/playwright/issues/36296' } do
    with_page do |page|
      page.content = <<~HTML
        <div style="visibility: hidden;">
          <div style="visibility: visible;">
            <button>Button</button>
          </div>
        </div>
      HTML
      expect(page.locator('body').aria_snapshot).to eq('')
    end
  end

  it 'should not show unhidden children of aria-hidden elements', annotation: { type: 'issue', description: 'https://github.com/microsoft/playwright/issues/36296' } do
    with_page do |page|
      page.content = <<~HTML
        <div aria-hidden="true">
          <div aria-hidden="false">
            <button>Button</button>
          </div>
        </div>
      HTML
      expect(page.locator('body').aria_snapshot).to eq('')
    end
  end

  it 'should snapshot placeholder when different from the name' do
    with_page do |page|
      page.content = '<input placeholder="Placeholder">'
      check_and_match_snapshot(page.locator('body'), <<~SNAPSHOT)
        - textbox "Placeholder"
      SNAPSHOT

      page.content = '<input placeholder="Placeholder" aria-label="Label">'
      check_and_match_snapshot(page.locator('body'), <<~SNAPSHOT)
        - textbox "Label":
          - /placeholder: Placeholder
      SNAPSHOT
    end
  end

  it 'match values both against regex and string' do
    with_page do |page|
      page.content = '<a href="/auth?r=/">Log in</a>'
      check_and_match_snapshot(page.locator('body'), <<~SNAPSHOT)
        - link "Log in":
          - /url: /auth?r=/
      SNAPSHOT
    end
  end

  it 'should include inert elements and elements outside of a modal dialog', annotation: { type: 'issue', description: 'https://github.com/microsoft/playwright/issues/36938' } do
    with_page do |page|
      page.content = <<~HTML
        <button>Hi</button>
        <button inert>Hello</button>
        <div inert>
          <button>Yay</button>
        </div>
        <dialog id=dialog>
          <button>Inside</button>
        </dialog>
        <script>
          document.getElementById('dialog').showModal();
        </script>
      HTML

      check_and_match_snapshot(page.locator('body'), <<~SNAPSHOT)
        - button "Hi"
        - button "Hello"
        - button "Yay"
        - dialog:
          - button "Inside"
      SNAPSHOT
    end
  end
end

# https://github.com/microsoft/playwright/blob/main/tests/page/page-aria-snapshot-json.spec.ts
RSpec.describe 'page-aria-snapshot-json' do
  it 'AR-096 should snapshot roles, names and text', sinatra: true do
    sinatra.get('/snapshot.svg') do
      content_type 'image/svg+xml'
      '<svg xmlns="http://www.w3.org/2000/svg" width="400" height="200"><text x="10" y="30">hello</text></svg>'
    end
    with_page do |page|
      page.goto("#{server_prefix}/snapshot.svg")
      expect(page.evaluate('document.body')).to be_nil
      expect(page.aria_snapshot_json(timeout: 2000)).to eq([{ 'role' => 'img', 'text' => 'hello' }])
      expect(page.aria_snapshot(mode: 'ai', timeout: 2000)).to eq(page.locator(':root').aria_snapshot(mode: 'ai'))
    end
  end
end

# https://github.com/microsoft/playwright/blob/main/tests/page/page-aria-snapshot-json.spec.ts
RSpec.describe 'page-aria-snapshot-json' do
  include Playwright::Test::Matchers

  it 'AR-097 should snapshot flags as properties' do
    with_page do |page|
      page.set_content(<<~HTML)
        <input type="checkbox" title="Check" checked required>
        <button disabled aria-required="true">Click</button>
        <input type="email" aria-label="Email" required aria-required="false">
        <textarea aria-label="Notes" required></textarea>
        <select aria-label="Country" required></select>
        <div role="textbox" aria-label="Custom" aria-required="TrUe"></div>
        <input aria-label="Optional" aria-required="false">
      HTML
      expected = [
        { 'role' => 'checkbox', 'name' => 'Check', 'checked' => true, 'required' => true },
        { 'role' => 'button', 'name' => 'Click', 'disabled' => true },
        { 'role' => 'textbox', 'name' => 'Email', 'required' => true },
        { 'role' => 'textbox', 'name' => 'Notes', 'required' => true },
        { 'role' => 'combobox', 'name' => 'Country', 'required' => true },
        { 'role' => 'textbox', 'name' => 'Custom', 'required' => true },
        { 'role' => 'textbox', 'name' => 'Optional' },
      ]
      expect(page.aria_snapshot_json).to eq(expected)
      expect(page.locator('body').aria_snapshot_json).to eq(expected)
      expect(page.locator('body').aria_snapshot).to eq(<<~YAML.chomp)
        - checkbox "Check" [checked] [required]
        - button "Click" [disabled]
        - textbox "Email" [required]
        - textbox "Notes" [required]
        - combobox "Country" [required]
        - textbox "Custom" [required]
        - textbox "Optional"
      YAML
      expect(page).to match_aria_snapshot(<<~YAML)
        - textbox "Email" [required]
        - textbox "Custom" [required=true]
        - textbox "Optional" [required=false]
      YAML
      expect(page).not_to match_aria_snapshot('- textbox "Email" [required=false]')
      expect(page).not_to match_aria_snapshot('- textbox "Optional" [required]')
    end
  end
end
