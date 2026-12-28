require 'spec_helper'

RSpec.describe 'page-click' do
  it 'should click the button @smoke', sinatra: true do
    with_page do |page|
      page.goto("#{server_prefix}/input/button.html")
      page.click('button')
      expect(page.evaluate("() => window['result']")).to eq('Clicked')
    end
  end

  it 'should click button inside frameset', sinatra: true do
    with_page do |page|
      page.goto("#{server_prefix}/frames/frameset.html")
      frame_element = page.query_selector('frame')
      frame_element.evaluate("frame => frame.src = '/input/button.html'")
      frame = frame_element.content_frame
      frame.click('button')
      expect(frame.evaluate("() => window['result']")).to eq('Clicked')
    end
  end

  # ~~~
  # https://github.com/microsoft/playwright/blob/main/tests/page/page-click.spec.ts
  # ~~~

  it 'should click shadow root button' do
    # https://github.com/microsoft/playwright/issues/37768
    with_page do |page|
      page.content = <<~HTML
      <my-button>
        <template shadowrootmode="open">
          <button><slot></slot></button>
        </template>
        <div>Foo</div>
      </my-button>
      HTML

      page.locator('my-button').click
    end
  end

  it 'should click with tweened mouse movement' do
    with_page do |page|
      page.content = <<~HTML
      <body style="margin: 0; padding: 0; height: 500px; width: 500px;">
        <div style="position: relative; top: 280px; left: 150px; width: 100px; height: 40px">Click me</div>
      </body>
      HTML

      if respond_to?(:browser_name) && browser_name == 'webkit'
        page.evaluate('() => new Promise(requestAnimationFrame)')
      end

      page.mouse.move(100, 100)
      page.evaluate(<<~JAVASCRIPT)
      () => {
        window['result'] = [];
        document.addEventListener('mousemove', event => {
          window['result'].push([event.clientX, event.clientY]);
        });
      }
      JAVASCRIPT

      page.locator('div').click(steps: 5)
      expect(page.evaluate('() => window["result"]')).to eq([
        [120, 140],
        [140, 180],
        [160, 220],
        [180, 260],
        [200, 300]
      ])
    end
  end

  it 'should wait for element to become non-inert' do
    with_page do |page|
      page.set_content('<div inert id=container><button onclick="window.__CLICKED=true;"><span>Click target</span></button></div>')
      click_promise = Concurrent::Promises.future { page.click('text=Click target') }
      give_it_a_chance_to_resolve(page)
      expect(page.evaluate('window.__CLICKED')).to be_nil
      expect(click_promise).not_to be_resolved
      page.evaluate("() => document.getElementById('container').removeAttribute('inert')")
      Timeout.timeout(5) { click_promise.value! }
      expect(page.evaluate('__CLICKED')).to eq(true)
    end
  end

  # https://github.com/microsoft/playwright/blob/v1.65.1/tests/page/page-click-timeout-1.spec.ts
  it 'should timeout waiting for inert element to become non-inert' do
    with_page do |page|
      page.set_content('<div inert><button onclick="javascript:window.__CLICKED=true;">Click target</button></div>')
      expect {
        page.click('text=Click target', timeout: 3000)
      }.to raise_error(Playwright::TimeoutError) { |error|
        expect(error.message).to include('Timeout 3000ms exceeded.')
        expect(error.message).to include('element is inert')
        expect(error.message).to include('retrying click action')
      }
      expect(page.evaluate('window.__CLICKED')).to be_nil
    end
  end
end

# https://github.com/microsoft/playwright/blob/main/tests/page/page-click.spec.ts
RSpec.describe 'page-click' do
  it 'CL-123 should click an inline element when its first child is visually hidden', sinatra: true do
    with_page do |page|
      page.set_content(<<~HTML)
        <style>
        i {
          position: absolute;
          width: 1px;
          height: 1px;
          overflow: hidden;
          clip-path: inset(50%);
        }
        </style>
        <p style="line-height: 27px">
          Before <span onclick='window.CLICKED = 42;'><i>woof</i><b>doggo</b></span> after
        </p>
      HTML
      page.click('span')
      expect(page.evaluate('CLICKED')).to eq(42)
    end
  end
end

# https://github.com/microsoft/playwright/blob/main/tests/page/page-click.spec.ts
RSpec.describe 'page-click' do
  it 'CL-030 should click a rotated button', sinatra: true do
    with_page do |page|
      page.goto("#{server_prefix}/input/rotatedButton.html")
      page.click('button')
      expect(page.evaluate('result')).to eq('Clicked')
      page.set_content(<<~HTML)
        <button onclick="window['clicked'] = event.isTrusted">Click target</button>
        <style>
          button {
            position: fixed;
            left: -280px;
            top: 80px;
            width: 360px;
            height: 80px;
            transform: rotate(45deg);
          }
        </style>
      HTML
      page.locator('button').click
      expect(page.evaluate('window.clicked')).to be(true)
    end
  end
end
