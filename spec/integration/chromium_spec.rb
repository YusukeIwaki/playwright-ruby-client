require 'spec_helper'
# https://github.com/microsoft/playwright/blob/main/tests/library/chromium/connect-over-cdp.spec.ts
require 'net/http'

RSpec.describe 'chromium' do
  before { skip unless chromium? }

  example_group 'ServiceWorker' do
    it 'should create a worker from a service worker', sinatra: true do
      with_page do |page|
        worker = page.context.expect_event('serviceworker') do
          page.goto("#{server_prefix}/serviceworkers/empty/sw.html")
        end
        expect(worker.evaluate('() => self.toString()')).to eq('[object ServiceWorkerGlobalScope]')
      end
    end

    it 'service_workers should return current workers', sinatra: true do
      with_context do |context|
        page = context.new_page
        worker = page.context.expect_event('serviceworker') do
          page.goto("#{server_prefix}/serviceworkers/empty/sw.html")
        end
        expect(context.service_workers.size).to eq(1)

        worker2 = page.context.expect_event('serviceworker') do
          page.goto("#{server_cross_process_prefix}/serviceworkers/empty/sw.html")
        end
        expect(context.service_workers.size).to eq(2)

        expect(context.service_workers).to include(worker)
        expect(context.service_workers).to include(worker2)
      end
    end

    it 'should not create a worker from a shared worker', sinatra: true do
      with_page do |page|
        page.goto(server_empty_page)
        page.evaluate("() => { new SharedWorker('data:text/javascript,console.log(\"hi\")'); }")
        expect(page.context.service_workers).to be_empty
      end
    end
  end

  example_group 'CDPSession' do
    before(:all) do
      @execution = Playwright.create(playwright_cli_executable_path: ENV['PLAYWRIGHT_CLI_EXECUTABLE_PATH'])
      @playwright_chromium = @execution.playwright.chromium
    end
    after(:all) do
      @execution.stop
    end
    let(:browser_type) { @playwright_chromium }

    it 'CD-001 should connect to an existing cdp session' do
      Dir.mktmpdir do |dir|
        browser_type.launch_persistent_context(dir, args: ['--remote-debugging-port=0']) do
          file = File.join(dir, 'DevToolsActivePort')
          Timeout.timeout(10) do
            sleep 0.05 until File.exist?(file) && File.read(file).match?(%r{^\d+\n/devtools/browser/.+})
          end
          port = File.read(file).lines.first.to_i
          browser_type.connect_over_cdp("http://127.0.0.1:#{port}/") do |connected|
            expect(connected.contexts.size).to eq(1)
          end
          browser_type.connect_over_cdp("remote-debugging://chromium?#{URI.encode_www_form(userDataDir: dir)}") do |connected|
            expect(connected.contexts.size).to eq(1)
          end
        end
      end
    end

    # https://github.com/microsoft/playwright/blob/v1.65.1/tests/library/chromium/connect-over-cdp.spec.ts
    it 'should connect to an existing cdp session twice', sinatra: true do
      browser_server = browser_type.launch(args: ["--remote-debugging-port=9339"])
      begin
        cdp_browser1 = browser_type.connect_over_cdp('http://127.0.0.1:9339/')
        cdp_browser2 = browser_type.connect_over_cdp('http://127.0.0.1:9339/')
        contexts1 = cdp_browser1.contexts
        expect(contexts1.size).to eq(1)
        context1 = contexts1.first
        page1 = context1.new_page
        page1.goto(server_empty_page)

        contexts2 = cdp_browser2.contexts
        expect(contexts2.size).to eq(1)
        context2 = contexts2.first
        page2 = context2.new_page
        page2.goto(server_empty_page)

        expect(context1.pages.size).to eq(2)
        expect(context2.pages.size).to eq(2)

        page1.evaluate("() => alert('dialog race')")
        expect(context2.pages.first.title).to eq('')

        cdp_browser1.close
        cdp_browser2.close
      ensure
        browser_server.close
      end
    end

    it 'should connect over a ws endpoint' do
      browser_server = browser_type.launch(args: ["--remote-debugging-port=9339"])
      resp = Net::HTTP.get_response(URI('http://localhost:9339/json/version/'))
      json = JSON.parse(resp.body)
      cdp_browser = browser_type.connect_over_cdp(json['webSocketDebuggerUrl'])
      expect(cdp_browser.contexts.size).to eq(1)
      cdp_browser.close
      browser_server.close
    end

    it 'should send extra headers with connect request' do
      browser_server = browser_type.launch(args: ["--remote-debugging-port=9339"])
      resp = Net::HTTP.get_response(URI('http://localhost:9339/json/version/'))
      json = JSON.parse(resp.body)
      headers = {
        'User-Agent' => 'Playwright',
        'foo' => 'bar',
      }
      cdp_browser = browser_type.connect_over_cdp(json['webSocketDebuggerUrl'], headers: headers)

      # TODO: check

      cdp_browser.close
      browser_server.close
    end

    it 'should skip default overrides with noDefaults', sinatra: true do
      sinatra.get('/download') do
        response.headers['Content-Type'] = 'application/octet-stream'
        response.headers['Content-Disposition'] = 'attachment; filename=file.txt'
        'Hello world'
      end

      browser_server = browser_type.launch(args: ["--remote-debugging-port=9339"])
      cdp_browser = nil
      begin
        cdp_browser = browser_type.connect_over_cdp('http://127.0.0.1:9339/', noDefaults: true)
        default_context = cdp_browser.contexts[0]
        page = default_context.new_page

        page.content = %(<a href="#{server_prefix}/download">download</a>)
        saw_download = false
        page.on('download', ->(_download) { saw_download = true })
        page.click('a')
        page.wait_for_timeout(500)
        expect(saw_download).to eq(false)
      ensure
        cdp_browser&.close
        browser_server.close
      end
    end

    it 'noDefaults should not affect new contexts' do
      browser_server = browser_type.launch(args: ["--remote-debugging-port=9339"])
      cdp_browser = nil
      begin
        cdp_browser = browser_type.connect_over_cdp('http://127.0.0.1:9339/', noDefaults: true)
        new_context = cdp_browser.new_context
        page = new_context.new_page
        expect(page.evaluate('() => document.hasFocus()')).to eq(true)
        new_context.close
      ensure
        cdp_browser&.close
        browser_server.close
      end
    end
  end
end

# https://github.com/microsoft/playwright/blob/main/tests/library/chromium/connect-over-cdp.spec.ts
RSpec.describe 'connect-over-cdp' do
  before { skip unless chromium? && !remote? }

  it 'CD-055 should work with registered selector engines' do
    browser_type.launch(args: ['--remote-debugging-port=9339']) do |server|
      existing = server.new_page
      existing.set_content('<div>existing</div>')
      existing.evaluate("() => console.log(document.querySelector('div'))")
      playwright.selectors.register('cdpTag', script: <<~JS)
        ({
          query: (root, selector) => root.querySelector(selector),
          queryAll: (root, selector) => Array.from(root.querySelectorAll(selector)),
        })
      JS
      browser_type.connect_over_cdp('http://127.0.0.1:9339/') do |connected|
        context = connected.contexts.first
        expect(context.pages.first.locator('cdpTag=div').text_content).to eq('existing')
        page = context.new_page
        page.set_content('<div>hello</div>')
        expect(page.locator('cdpTag=div').text_content).to eq('hello')
      end
    end
  end

  it 'CD-056 should respect the test id attribute in strict mode errors' do
    browser_type.launch(args: ['--remote-debugging-port=9339']) do
      playwright.selectors.set_test_id_attribute('data-foo')
      browser_type.connect_over_cdp('http://127.0.0.1:9339/') do |connected|
        page = connected.contexts.first.new_page
        page.set_content('<button data-foo="a">x</button><button data-foo="b">x</button>')
        expect { page.locator('button').click }.to raise_error(/aka get_by_test_id\("a"\)/)
      end
    ensure
      playwright.selectors.set_test_id_attribute('data-testid')
    end
  end
end

# https://github.com/microsoft/playwright/blob/main/tests/library/chromium/connect-over-cdp.spec.ts
RSpec.describe 'connect-over-cdp' do
  it 'CD-058 should click in a background page with noDefaults' do
    skip unless chromium? && !remote?

    browser_type.launch(args: ['--remote-debugging-port=9339']) do
      browser_type.connect_over_cdp('http://127.0.0.1:9339/', noDefaults: true) do |connected|
        context = connected.contexts.first
        page = context.new_page
        page.set_content(%q{<button onclick="this.textContent = 'Clicked'">Click me</button>})
        context.new_page.bring_to_front
        button = page.get_by_role('button')
        button.click(timeout: 5000)
        expect(button.text_content).to eq('Clicked')
      end
    end
  end
end

# https://github.com/microsoft/playwright/blob/main/tests/library/chromium/chromium.spec.ts
RSpec.describe 'chromium' do
  it 'CR-048 should emit console messages from service worker with a page listener only', sinatra: true do
    skip unless chromium?

    with_page do |page|
      worker = page.context.expect_event('serviceworker') do
        page.goto("#{server_prefix}/serviceworkers/empty/sw.html")
      end
      message = page.expect_console_message do
        worker.evaluate("() => console.log('hello from service worker')")
      end
      expect(message.text).to eq('hello from service worker')
      expect(message.worker).to eq(worker)
    end
  end
end

# https://github.com/microsoft/playwright/blob/main/tests/library/chromium/extensions.spec.ts
RSpec.describe 'extensions' do
  it 'CR-037 should give access to the service worker' do
    skip unless chromium? && !remote?
    extension = File.expand_path('../assets/extension-mv3-simple', __dir__)
    timezone = with_page { |page| page.evaluate('Intl.DateTimeFormat().resolvedOptions().timeZone') }
    timezone_id = timezone == 'Asia/Tokyo' ? 'America/Jamaica' : 'Asia/Tokyo'
    args = ["--disable-extensions-except=#{extension}", "--load-extension=#{extension}"]
    browser_type.launch_persistent_context('', channel: 'chromium', args: args, timezoneId: timezone_id) do |context|
      worker = context.service_workers.first || context.expect_event('serviceworker', timeout: 5000) {}
      expect(context.service_workers).to include(worker)
      Timeout.timeout(5) { sleep 0.05 until worker.evaluate('globalThis.MAGIC') == 42 }
      expect(worker.evaluate('globalThis.initialTimezone')).to eq(
        'timezone' => timezone_id,
        'localDate' => timezone_id == 'Asia/Tokyo' ? '2030-01-01T14:00:00.000Z' : '2030-01-02T04:00:00.000Z',
      )
    end
  end
end
