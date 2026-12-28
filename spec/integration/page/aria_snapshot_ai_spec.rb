require 'spec_helper'
# https://github.com/microsoft/playwright/blob/main/tests/page/page-aria-snapshot-ai.spec.ts
require "playwright/test"

# https://github.com/microsoft/playwright/blob/release-1.64/tests/page/page-aria-snapshot-ai.spec.ts
# Helper matching upstream's toContainYaml: strip common indent, then check string inclusion.
def unshift(text)
  lines = text.split("\n").reject { |l| l.strip.empty? }
  min_indent = lines.map { |l| l.match(/^(\s*)/)[1].length }.min || 0
  lines.map { |l| l[min_indent..] }.join("\n")
end

# Upstream helper: page.ariaSnapshot({ ...options, mode: 'ai' })
def snapshot_for_ai(page, timeout: nil, depth: nil)
  page.snapshot_for_ai(timeout: timeout, depth: depth)
end

RSpec.describe 'ariaSnapshot AI' do
  include Playwright::Test::Matchers

  it 'AR-174 should shorten links without changing their targets in ai mode', sinatra: true do
    with_page do |page|
      page.goto(server_empty_page)
      page.set_content(<<~HTML)
        <base href="#{server_prefix}/docs/">
        <style>a { cursor: pointer; }</style>
        <a href="#{server_prefix}/docs/guide?query=1#section">Guide</a>
        <a href="#{server_prefix}/other?query=2#section">Other</a>
        <a href="#{server_cross_process_prefix}/docs/guide?query=3#section">External</a>
        <a href="#{server_prefix}/docs/part:one">Colon</a>
        <a href="#{server_prefix}//other/path">Double slash</a>
        <a href="?query=4#section">Query</a>
        <a href="#section">Fragment</a>
        <a href="mailto:hello@example.com">Email</a>
      HTML
      snapshot = snapshot_for_ai(page)
      expect(snapshot).to include(unshift(<<~YAML))
        - generic [active] [ref=e1]:
          - link "Guide" [ref=e2] [cursor=pointer]:
            - /url: guide?query=1#section
          - link "Other" [ref=e3] [cursor=pointer]:
            - /url: /other?query=2#section
          - link "External" [ref=e4] [cursor=pointer]:
            - /url: #{server_cross_process_prefix}/docs/guide?query=3#section
          - link "Colon" [ref=e5] [cursor=pointer]:
            - /url: /docs/part:one
          - link "Double slash" [ref=e6] [cursor=pointer]:
            - /url: #{server_prefix}//other/path
          - link "Query" [ref=e7] [cursor=pointer]:
            - /url: "?query=4#section"
          - link "Fragment" [ref=e8] [cursor=pointer]:
            - /url: "#section"
          - link "Email" [ref=e9] [cursor=pointer]:
            - /url: mailto:hello@example.com
      YAML
      expect(page.locator('body').aria_snapshot).to include("/url: #{server_prefix}/docs/guide?query=1#section")
      page.locator('base').evaluate("base => base.setAttribute('href', location.href)")
      expect(snapshot_for_ai(page)).to include('/url: /docs/guide?query=1#section')
    end
  end

  it 'AR-082 should snapshot frameset pages', sinatra: true do
    sinatra.get('/frameset.html') { '<frameset rows="50%,50%"><frameset cols="50%,50%"><frame src="/frame-one.html"><frame src="/frame-two.html"></frameset><frame src="/frame-three.html"></frameset>' }
    %w[one two three].each do |name|
      sinatra.get("/frame-#{name}.html") { "<button>Button #{name}</button>" }
    end
    with_page do |page|
      page.goto("#{server_prefix}/frameset.html")
      snapshot = snapshot_for_ai(page)
      expect(snapshot).to include(unshift(<<~YAML))
        - generic [active] [ref=e1]:
          - generic [ref=e2]:
            - iframe [ref=e3]:
              - /baseURI: #{server_prefix}/frame-one.html
              - button "Button one" [ref=f1e2]
            - iframe [ref=e4]:
              - /baseURI: #{server_prefix}/frame-two.html
              - button "Button two" [ref=f2e2]
          - iframe [ref=e5]:
            - /baseURI: #{server_prefix}/frame-three.html
            - button "Button three" [ref=f3e2]
      YAML
      expect(page.get_by_ref('f2e2').text_content).to eq('Button two')
    end
  end

  it 'AR-084 should stitch iframes inside a frameset frame', sinatra: true do
    sinatra.get('/frameset-with-iframe.html') { '<frameset><frame src="/frame-with-iframe.html"></frameset>' }
    sinatra.get('/frame-with-iframe.html') { '<button>In frame</button><iframe srcdoc="<button>In iframe</button>"></iframe>' }
    with_page do |page|
      page.goto("#{server_prefix}/frameset-with-iframe.html")
      snapshot = snapshot_for_ai(page)
      expect(snapshot).to include(unshift(<<~YAML))
        - iframe [ref=e2]:
          - /baseURI: #{server_prefix}/frame-with-iframe.html
          - generic [ref=f1e1]:
            - button "In frame" [ref=f1e2]
            - iframe [ref=f1e3]:
              - /baseURI: #{server_prefix}/frame-with-iframe.html
              - button "In iframe" [ref=f2e2]
      YAML
      expect(page.get_by_ref('f1e2').text_content).to eq('In frame')
      expect(page.get_by_ref('f2e2').text_content).to eq('In iframe')
    end
  end

  it 'AR-085 should stitch nested frameset documents', sinatra: true do
    sinatra.get('/outer-frameset.html') { '<frameset><frame src="/inner-frameset.html"></frameset>' }
    sinatra.get('/inner-frameset.html') { '<frameset><frameset><frame src="/leaf.html"></frameset></frameset>' }
    sinatra.get('/leaf.html') { '<button>Leaf button</button>' }
    with_page do |page|
      page.goto("#{server_prefix}/outer-frameset.html")
      snapshot = snapshot_for_ai(page)
      expect(snapshot).to include(unshift(<<~YAML))
        - iframe [ref=e2]:
          - /baseURI: #{server_prefix}/inner-frameset.html
          - iframe [ref=f1e3]:
            - /baseURI: #{server_prefix}/leaf.html
            - button "Leaf button" [ref=f2e2]
      YAML
      expect(page.get_by_ref('f2e2').text_content).to eq('Leaf button')
    end
  end

  it 'AR-093 should not include hidden iframes', sinatra: true do
    with_page do |page|
      page.set_content(<<~HTML)
        <iframe name="visible" srcdoc="<button>Visible</button>"></iframe>
        <iframe name="hidden" style="visibility: hidden" srcdoc="<button>Hidden</button>"></iframe>
        <iframe name="none" style="display: none" srcdoc="<button>None</button>"></iframe>
      HTML
      snapshot = snapshot_for_ai(page)
      expect(snapshot).to include(unshift(<<~YAML))
        - iframe [ref=e2]:
          - /baseURI: about:blank
          - button "Visible" [ref=f1e2]
      YAML
      expect(snapshot).not_to include('Hidden')
      expect(snapshot).not_to include('None')
    end
  end

  it 'should generate refs' do
    with_page do |page|
      page.content = '<button>One</button><button>Two</button><button>Three</button>'

      snapshot1 = snapshot_for_ai(page)
      expect(snapshot1).to include(unshift(<<~YAML))
        - generic [active] [ref=e1]:
          - button "One" [ref=e2]
          - button "Two" [ref=e3]
          - button "Three" [ref=e4]
      YAML
      expect(page.get_by_ref('e2')).to have_text('One')
      expect(page.get_by_ref('e3')).to have_text('Two')
      expect(page.get_by_ref('e4')).to have_text('Three')

      page.get_by_ref('e3').evaluate("e => e.textContent = 'Not Two'")

      snapshot2 = snapshot_for_ai(page)
      expect(snapshot2).to include(unshift(<<~YAML))
        - generic [active] [ref=e1]:
          - button "One" [ref=e2]
          - button "Not Two" [ref=e5]
          - button "Three" [ref=e4]
      YAML
    end
  end

  it 'should list iframes' do
    with_page do |page|
      page.content = '<h1>Hello</h1><iframe name="foo" src="data:text/html,<h1>World</h1>">'

      snapshot1 = snapshot_for_ai(page)
      expect(snapshot1).to include('- iframe')

      frame_snapshot = page.frame_locator('iframe').locator('body').aria_snapshot
      expect(frame_snapshot).to eq('- heading "World" [level=1]')
    end
  end

  it 'should snapshot a locator inside an iframe' do
    with_page do |page|
      page.content = '<h1>Main Page</h1><iframe srcdoc="<ul><li>Item 1</li><li>Item 2</li></ul>"></iframe>'

      list = page.frames[1].locator('ul')
      snapshot = list.aria_snapshot(mode: 'ai')
      expect(snapshot).to include(unshift(<<~YAML))
        - list [ref=f1e1]:
          - listitem [ref=f1e2]: Item 1
          - listitem [ref=f1e3]: Item 2
      YAML
    end
  end

  it 'AR-051 should limit depth across iframe boundary' do
    with_page do |page|
      page.content = <<~HTML
        <nav>
          <iframe srcdoc="<ul><li><button>Deep</button></li></ul>"></iframe>
        </nav>
      HTML

      snapshot = snapshot_for_ai(page, depth: 3)
      expect(snapshot).to include(unshift(<<~YAML))
        - navigation [ref=e2]:
          - iframe [ref=e3]:
            - /baseURI: about:blank
            - list [ref=f1e2]:
              - listitem [ref=f1e3]
      YAML
      expect(snapshot).not_to include('button')
    end
  end

  it 'AR-052 should stitch all frame snapshots', sinatra: true do
    with_page do |page|
      page.goto("#{server_prefix}/frames/nested-frames.html")
      snapshot = snapshot_for_ai(page)
      expect(snapshot).to include(unshift(<<~YAML))
        - generic [active] [ref=e1]:
          - iframe [ref=e2]:
            - /baseURI: #{server_prefix}/frames/two-frames.html
            - generic [ref=f1e1]:
              - iframe [ref=f1e2]:
                - /baseURI: #{server_prefix}/frames/frame.html
                - generic [ref=f3e1]: Hi, I'm frame
              - iframe [ref=f1e3]:
                - /baseURI: #{server_prefix}/frames/frame.html
                - generic [ref=f4e1]: Hi, I'm frame
          - iframe [ref=e3]:
            - /baseURI: #{server_prefix}/frames/frame.html
            - generic [ref=f2e1]: Hi, I'm frame
      YAML

      href = page.get_by_ref('e1').evaluate('e => e.ownerDocument.defaultView.location.href')
      expect(href).to eq("#{server_prefix}/frames/nested-frames.html")

      href2 = page.get_by_ref('f1e2').evaluate('e => e.ownerDocument.defaultView.location.href')
      expect(href2).to eq("#{server_prefix}/frames/two-frames.html")

      href3 = page.get_by_ref('f4e2').evaluate('e => e.ownerDocument.defaultView.location.href')
      expect(href3).to eq("#{server_prefix}/frames/frame.html")

      resolved = page.get_by_ref('e1').normalize
      expect(resolved.to_s).to eq('locator("body")')

      resolved2 = page.get_by_ref('f4e2').normalize
      expect(resolved2.to_s).to eq(
        %q{locator("iframe[name=\"2frames\"]").content_frame.locator("iframe[name=\"dos\"]").content_frame.get_by_text("Hi, I'm frame")}
      )

      # Should tolerate .describe().
      resolved3 = page.get_by_ref('f3e2').describe('foo bar').normalize
      expect(resolved3.to_s).to eq(
        %q{locator("iframe[name=\"2frames\"]").content_frame.locator("iframe[name=\"uno\"]").content_frame.get_by_text("Hi, I'm frame")}
      )

      expect {
        page.get_by_ref('e1000').normalize
      }.to raise_error(/No element matching aria-ref=e1000/)

      page.frame_locator('iframe[name="2frames"]').locator('body').evaluate(<<~JS, arg: "#{server_cross_process_prefix}/docs/")
        (body, base) => {
          body.innerHTML = '<base href="' + base + '"><a style="cursor: pointer" href="' + base + 'guide?query=1#section">Guide</a>';
        }
      JS
      expect(snapshot_for_ai(page)).to include(unshift(<<~YAML))
        - generic [active] [ref=e1]:
          - iframe [ref=e2]:
            - /baseURI: #{server_cross_process_prefix}/docs/
            - link "Guide" [ref=f1e4] [cursor=pointer]:
              - /url: guide?query=1#section
      YAML
    end
  end

  it 'AR-054 should persist iframe references' do
    with_page do |page|
      page.content = <<~HTML
        <ul>
          <li><iframe srcdoc="<button>button1</button>"></iframe></li>
          <li><iframe srcdoc="<button>button2</button>"></iframe></li>
        </ul>
      HTML

      expect(snapshot_for_ai(page)).to include(unshift(<<~YAML))
        - list [ref=e2]:
          - listitem [ref=e3]:
            - iframe [ref=e4]:
              - /baseURI: about:blank
              - button "button1" [ref=f1e2]
          - listitem [ref=e5]:
            - iframe [ref=e6]:
              - /baseURI: about:blank
              - button "button2" [ref=f2e2]
      YAML

      page.evaluate("() => document.querySelector('iframe').remove()")
      expect(snapshot_for_ai(page)).to include(unshift(<<~YAML))
        - list [ref=e2]:
          - listitem [ref=e3]
          - listitem [ref=e5]:
            - iframe [ref=e6]:
              - /baseURI: about:blank
              - button "button2" [ref=f2e2]
      YAML
      expect(page.get_by_ref('f2e2')).to have_text('button2')

      page.evaluate(<<~JS)
        () => {
          const frame = document.createElement('iframe');
          frame.setAttribute('srcdoc', '<button>button1</button>');
          document.querySelector('li').appendChild(frame);
        }
      JS
      expect(snapshot_for_ai(page)).to include(unshift(<<~YAML))
        - list [ref=e2]:
          - listitem [ref=e3]:
            - iframe [ref=e7]:
              - /baseURI: about:blank
              - button "button1" [ref=f3e2]
          - listitem [ref=e5]:
            - iframe [ref=e6]:
              - /baseURI: about:blank
              - button "button2" [ref=f2e2]
      YAML
      expect(page.get_by_ref('f3e2')).to have_text('button1')
      expect(page.get_by_ref('f2e2')).to have_text('button2')
    end
  end

  it 'should not generate refs for elements with pointer-events:none' do
    with_page do |page|
      page.content = <<~HTML
        <button style="pointer-events: none">no-ref</button>
        <div style="pointer-events: none">
          <button style="pointer-events: auto">with-ref</button>
        </div>
        <div style="pointer-events: none">
          <div style="pointer-events: initial">
            <button>with-ref</button>
          </div>
        </div>
        <div style="pointer-events: none">
          <div style="pointer-events: auto">
            <button>with-ref</button>
          </div>
        </div>
        <div style="pointer-events: auto">
          <div style="pointer-events: none">
            <button>no-ref</button>
          </div>
        </div>
      HTML

      snapshot = snapshot_for_ai(page)
      expect(snapshot).to include(unshift(<<~YAML))
        - generic [active] [ref=e1]:
          - button "no-ref"
          - button "with-ref" [ref=e2]
          - button "with-ref" [ref=e4]
          - button "with-ref" [ref=e6]
          - generic [ref=e7]:
            - generic:
              - button "no-ref"
      YAML
    end
  end

  it 'emit generic roles for nodes w/o roles' do
    with_page do |page|
      page.content = <<~HTML
        <style>
        input {
          width: 0;
          height: 0;
          opacity: 0;
        }
        </style>
        <div>
          <label>
            <span>
              <input type="radio" value="Apple" checked="">
            </span>
            <span>Apple</span>
          </label>
          <label>
            <span>
              <input type="radio" value="Pear">
            </span>
            <span>Pear</span>
          </label>
          <label>
            <span>
              <input type="radio" value="Orange">
            </span>
            <span>Orange</span>
          </label>
        </div>
      HTML

      snapshot = snapshot_for_ai(page)
      expect(snapshot).to include(unshift(<<~YAML))
        - generic [ref=e2]:
          - generic [ref=e3]:
            - generic [ref=e4]:
              - radio "Apple" [checked]
            - text: Apple
          - generic [ref=e5]:
            - generic [ref=e6]:
              - radio "Pear"
            - text: Pear
          - generic [ref=e7]:
            - generic [ref=e8]:
              - radio "Orange"
            - text: Orange
      YAML
    end
  end

  it 'should collapse generic nodes' do
    with_page do |page|
      page.content = '<div><div><div><button>Button</button></div></div></div>'

      snapshot = snapshot_for_ai(page)
      expect(snapshot).to include('- button "Button" [ref=e5]')
    end
  end

  it 'should include cursor pointer hint' do
    with_page do |page|
      page.content = '<button style="cursor: pointer">Button</button>'

      snapshot = snapshot_for_ai(page)
      expect(snapshot).to include('- button "Button" [ref=e2] [cursor=pointer]')
    end
  end

  it 'should not nest cursor pointer hints' do
    with_page do |page|
      page.content = <<~HTML
        <a style="cursor: pointer" href="about:blank">
          Link with a button
          <button style="cursor: pointer">Button</button>
        </a>
      HTML

      snapshot = snapshot_for_ai(page)
      expect(snapshot).to include(unshift(<<~YAML))
        - link [ref=e2] [cursor=pointer]:
          - /url: about:blank
          - text: Link with a button
          - button "Button" [ref=e3]
      YAML
    end
  end

  it 'should gracefully fallback when child frame cant be captured', sinatra: true do
    with_page do |page|
      page.set_content(<<~HTML, waitUntil: 'domcontentloaded')
        <p>Test</p>
        <iframe src="#{server_prefix}/redirectloop1.html#depth=100000"></iframe>
      HTML

      snapshot = snapshot_for_ai(page)
      expect(snapshot).to include(unshift(<<~YAML))
        - generic [active] [ref=e1]:
          - paragraph [ref=e2]: Test
          - iframe [ref=e3]
      YAML
    end
  end

  it 'should auto-wait for navigation', sinatra: true do
    with_page do |page|
      page.goto("#{server_prefix}/frames/frame.html")
      # Upstream uses Promise.all([reload, snapshotForAI]) to test concurrent auto-wait.
      snapshot = nil
      reload_future = Concurrent::Promises.future { page.evaluate('window.location.reload()') }
      snapshot = snapshot_for_ai(page)
      reload_future.value!
      expect(snapshot).to include('Hi, I\'m frame')
    end
  end

  it 'should show visible children of hidden elements' do
    with_page do |page|
      page.content = <<~HTML
        <div style="visibility: hidden">
          <div style="visibility: visible">
            <button>Visible</button>
          </div>
          <div style="visibility: hidden">
            <button style="visibility: visible">Visible</button>
          </div>
          <div>
            <div style="visibility: visible">
              <button style="visibility: hidden">Hidden</button>
            </div>
            <button>Hidden</button>
          </div>
        </div>
      HTML

      snapshot = snapshot_for_ai(page)
      expect(snapshot).to eq(unshift(<<~YAML))
        - generic [active] [ref=e1]:
          - button "Visible" [ref=e3]
          - button "Visible" [ref=e4]
      YAML
    end
  end

  it 'should include active element information' do
    with_page do |page|
      page.content = <<~HTML
        <button id="btn1">Button 1</button>
        <button id="btn2" autofocus>Button 2</button>
        <div>Not focusable</div>
      HTML

      page.wait_for_function("document.activeElement && document.activeElement.id == 'btn2'")

      snapshot = snapshot_for_ai(page)
      expect(snapshot).to include(unshift(<<~YAML))
        - generic [ref=e1]:
          - button "Button 1" [ref=e2]
          - button "Button 2" [active] [ref=e3]
          - generic [ref=e4]: Not focusable
      YAML
    end
  end

  it 'should update active element on focus' do
    with_page do |page|
      page.content = <<~HTML
        <input id="input1" placeholder="First input">
        <input id="input2" placeholder="Second input">
      HTML

      initial_snapshot = snapshot_for_ai(page)
      expect(initial_snapshot).to include(unshift(<<~YAML))
        - generic [active] [ref=e1]:
          - textbox "First input" [ref=e2]
          - textbox "Second input" [ref=e3]
      YAML

      page.locator('#input2').focus

      after_focus_snapshot = snapshot_for_ai(page)
      expect(after_focus_snapshot).to include(unshift(<<~YAML))
        - generic [ref=e1]:
          - textbox "First input" [ref=e2]
          - textbox "Second input" [active] [ref=e3]
      YAML
    end
  end

  it 'AR-079 should mark iframe as active when it contains focused element' do
    with_page do |page|
      page.content = <<~HTML
        <input id="regular-input" placeholder="Regular input">
        <iframe src="data:text/html,<input id='iframe-input' placeholder='Input in iframe'>" tabindex="0"></iframe>
      HTML

      page.frame_locator('iframe').locator('#iframe-input').focus
      snapshot = snapshot_for_ai(page)

      expect(snapshot).to include(unshift(<<~YAML))
        - generic [ref=e1]:
          - textbox "Regular input" [ref=e2]
          - iframe [active] [ref=e3]:
            - /baseURI: data:text/html,<input id='iframe-input' placeholder='Input in iframe'>
            - textbox "Input in iframe" [active] [ref=f1e2]
      YAML
    end
  end

  it 'return empty snapshot when iframe is not loaded', sinatra: true do
    with_page do |page|
      page.content = <<~HTML
        <div style="height: 5000px;">Test</div>
        <iframe loading="lazy" src="#{server_prefix}/frame.html"></iframe>
      HTML

      page.wait_for_selector('iframe')

      snapshot = snapshot_for_ai(page, timeout: 3000)
      expect(snapshot).to include(unshift(<<~YAML))
        - generic [active] [ref=e1]:
          - generic [ref=e2]: Test
          - iframe [ref=e3]
      YAML
    end
  end

  it 'AR-081 should support many properties on iframes' do
    with_page do |page|
      page.content = <<~HTML
        <input id="regular-input" placeholder="Regular input">
        <iframe style='cursor: pointer' src="data:text/html,<input id='iframe-input' placeholder='Input in iframe'/>" tabindex="0"></iframe>
      HTML

      page.frame_locator('iframe').locator('#iframe-input').focus
      snapshot = snapshot_for_ai(page)

      expect(snapshot).to include(unshift(<<~YAML))
        - generic [ref=e1]:
          - textbox "Regular input" [ref=e2]
          - iframe [active] [ref=e3] [cursor=pointer]:
            - /baseURI: data:text/html,<input id='iframe-input' placeholder='Input in iframe'/>
            - textbox "Input in iframe" [active] [ref=f1e2]
      YAML
    end
  end

  it 'should collapse inline generic nodes' do
    with_page do |page|
      page.content = <<~HTML
        <ul>
          <li><b>3</b> <abbr>bds</abbr></li>
          <li><b>2</b> <abbr>ba</abbr></li>
          <li><b>1,200</b> <abbr>sqft</abbr></li>
        </ul>
        <ul>
          <li><div>3</div></li>
          <li><div>2</div></li>
          <li><div>1,200</div></li>
        </ul>
      HTML

      snapshot = snapshot_for_ai(page)
      expect(snapshot).to include(unshift(<<~YAML))
        - generic [active] [ref=e1]:
          - list [ref=e2]:
            - listitem [ref=e3]: 3 bds
            - listitem [ref=e4]: 2 ba
            - listitem [ref=e5]: 1,200 sqft
          - list [ref=e6]:
            - listitem [ref=e7]:
              - generic [ref=e8]: "3"
            - listitem [ref=e9]:
              - generic [ref=e10]: "2"
            - listitem [ref=e11]:
              - generic [ref=e12]: 1,200
      YAML
    end
  end

  it 'should not remove generic nodes with title' do
    with_page do |page|
      page.content = '<div title="Element title">Element content</div>'

      snapshot = snapshot_for_ai(page)
      expect(snapshot).to include('generic "Element title" [ref=e2]')
    end
  end

  it 'should limit depth' do
    with_page do |page|
      page.content = <<~HTML
        <ul>
          <li>item1</li>
          <a href="about:blank" style="cursor:pointer">link</a>
          <li>
            <ul id=target>
              <li>item2</li>
              <li>
                <ul>
                  <li>item3</li>
                </ul>
              </li>
            </ul>
          </li>
        </ul>
      HTML

      snapshot1 = snapshot_for_ai(page, depth: 1)
      expect(snapshot1).to include(unshift(<<~YAML))
        - list [ref=e2]:
          - listitem [ref=e3]: item1
          - link "link" [ref=e4] [cursor=pointer]:
            - /url: about:blank
          - listitem [ref=e5]
      YAML

      snapshot2 = snapshot_for_ai(page, depth: 3)
      expect(snapshot2).to include(unshift(<<~YAML))
        - list [ref=e2]:
          - listitem [ref=e3]: item1
          - link "link" [ref=e4] [cursor=pointer]:
            - /url: about:blank
          - listitem [ref=e5]:
            - list [ref=e6]:
              - listitem [ref=e7]: item2
              - listitem [ref=e8]
      YAML

      snapshot3 = snapshot_for_ai(page, depth: 100)
      expect(snapshot3).to include(unshift(<<~YAML))
        - list [ref=e2]:
          - listitem [ref=e3]: item1
          - link "link" [ref=e4] [cursor=pointer]:
            - /url: about:blank
          - listitem [ref=e5]:
            - list [ref=e6]:
              - listitem [ref=e7]: item2
              - listitem [ref=e8]:
                - list [ref=e9]:
                  - listitem [ref=e10]: item3
      YAML

      snapshot4 = page.locator('#target').aria_snapshot(mode: 'ai', depth: 1)
      expect(snapshot4).to include(unshift(<<~YAML))
        - list [ref=e6]:
          - listitem [ref=e7]: item2
          - listitem [ref=e8]
      YAML
    end
  end

  # https://github.com/microsoft/playwright/blob/v1.63.0/tests/page/page-aria-snapshot-ai.spec.ts
  it 'should keep the name when the contributing wrapper collapses into repeating text' do
    with_page do |page|
      page.content = <<~HTML
        <button>
          <span>
            <span>
              <svg focusable="false" tabindex="-1" aria-hidden="true" viewBox="0 0 448 512">
                <path d="M416 208H272V64c0-17.67-14.33-32-32-32h-32c-17.67 0-32 14.33-32 32v144H32c-17.67 0-32 14.33-32 32v32c0 17.67 14.33 32 32 32h144v144c0 17.67 14.33 32 32 32h32c17.67 0 32-14.33 32-32V304h144c17.67 0 32-14.33 32-32v-32c0-17.67-14.33-32-32-32z"/>
              </svg>
            </span>
            <span>Add New Item</span>
          </span>
        </button>
      HTML
      snapshot = snapshot_for_ai(page)
      expect(snapshot).to include(unshift(<<~YAML))
        - button "Add New Item" [ref=e2]
      YAML
    end
  end

  it 'should omit images without an accessible name' do
    with_page do |page|
      page.content = <<~HTML
        <img src="data:image/gif;base64,R0lGODlhAQABAAAAACwAAAAAAQABAAA=">
        <img alt="A cat" src="data:image/gif;base64,R0lGODlhAQABAAAAACwAAAAAAQABAAA=">
        <img style="cursor: pointer" src="data:image/gif;base64,R0lGODlhAQABAAAAACwAAAAAAQABAAA=">
      HTML
      snapshot = snapshot_for_ai(page)
      expect(snapshot).to include(unshift(<<~YAML))
        - generic [active] [ref=e1]:
          - img "A cat" [ref=e3]
          - img [ref=e4] [cursor=pointer]
      YAML
      expect(snapshot).not_to include('[ref=e2]')
    end
  end

  it 'should keep icon-only clickable elements' do
    with_page do |page|
      page.content = <<~HTML
        <div style="cursor: pointer" aria-haspopup="true"><i><svg viewBox="0 0 1024 1024"><use xlink:href="#icon"></use></svg></i></div>
        <img style="cursor: pointer" src="data:image/gif;base64,R0lGODlhAQABAAAAACwAAAAAAQABAAA=">
        <a style="cursor: pointer" href="/target"><svg viewBox="0 0 1024 1024"><use xlink:href="#icon"></use></svg></a>
        <div onclick="void 0"><svg viewBox="0 0 1024 1024"><use xlink:href="#icon"></use></svg></div>
      HTML
      snapshot = snapshot_for_ai(page)
      expect(snapshot).to include(unshift(<<~YAML))
        - generic [active] [ref=e1]:
          - generic [ref=e2] [cursor=pointer]
          - img [ref=e5] [cursor=pointer]
          - link [ref=e6] [cursor=pointer]:
            - /url: /target
      YAML
    end
  end

  it 'should annotate aria-hidden elements' do
    with_page do |page|
      page.content = <<~HTML
        <h2>Visible heading</h2>
        <div aria-hidden="true">
          <h1>Hidden heading</h1>
          <p>Hidden content</p>
        </div>
        <h2>After hidden</h2>
      HTML
      snapshot = snapshot_for_ai(page)
      expect(snapshot).to include(unshift(<<~YAML))
        - generic [active] [ref=e1]:
          - heading "Visible heading" [level=2] [ref=e2]
          - generic [aria-hidden] [ref=e3]:
            - heading [level=1] [ref=e4]: Hidden heading
            - paragraph [ref=e5]: Hidden content
          - heading "After hidden" [level=2] [ref=e6]
      YAML
      expect(page.locator('body').aria_snapshot).not_to include('Hidden content')
    end
  end

  it 'should only annotate the top element in a hidden subtree' do
    with_page do |page|
      page.content = <<~HTML
        <div aria-hidden="true">
          <h1>Heading</h1>
          <p>Paragraph</p>
        </div>
      HTML
      snapshot = snapshot_for_ai(page)
      expect(snapshot).to include(unshift(<<~YAML))
        - generic [aria-hidden] [ref=e2]:
          - heading [level=1] [ref=e3]: Heading
          - paragraph [ref=e4]: Paragraph
      YAML
    end
  end

end
