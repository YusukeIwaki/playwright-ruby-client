require 'spec_helper'
# https://github.com/microsoft/playwright/blob/main/tests/library/har.spec.ts
require 'open3'
require 'tmpdir'

RSpec.describe 'HAR' do
  def parse_har_file(file)
    har = JSON.parse(File.read(file))
    har['log']
  end

  def parse_har_zip(file)
    content, stderr, status = Open3.capture3('unzip', '-p', file, 'har.har')
    raise "failed to read har archive:\n#{stderr}" unless status.success?

    { 'har.har' => content }
  end

  it 'HA-003 should have pages' do
    log = with_page_with_har do |page|
      page.goto('data:text/html,<title>Hello</title>')
      page.wait_for_load_state(state: 'domcontentloaded')
      other = page.context.new_page
      other.expect_event('dialog') do
        other.goto('data:text/html,<body onload="alert(1)">', waitUntil: 'commit')
      end
    end
    expect(log['pages'].size).to eq(2)
    entry = log['pages'].first
    expect(entry['id']).to be_truthy
    expect(entry['title']).to eq('Hello')
    expect(Time.iso8601(entry['startedDateTime'])).to be > Time.now - 3600
    expect(entry['pageTimings']['onContentLoad']).to be > 0
    expect(entry['pageTimings']['onLoad']).to be > 0
  end

  def with_page_with_har(**options, &block)
    Dir.mktmpdir do |dir|
      har_path = File.join(dir, 'test.har')

      options[:record_har_path] = har_path
      with_context(**options) do |context|
        block.call(context.new_page)
      end
      parse_har_file(har_path)
    end
  end

  it 'should have version and creator', sinatra: true do
    log = with_page_with_har do |page|
      page.goto(server_empty_page)
    end
    expect(log['version']).to eq('1.2')
    expect(log['creator']['name']).to eq('Playwright')
  end

  it 'should include set-cookies without equals sign as nameless', sinatra: true, annotation: { type: 'issue', description: 'https://github.com/microsoft/playwright/issues/43155' } do
    sinatra.get('/empty.html') do
      headers 'Set-Cookie' => ['token; HttpOnly']
      ''
    end
    log = with_page_with_har do |page|
      page.goto(server_empty_page)
    end
    expect(log['entries'][0]['response']['cookies']).to eq([{ 'name' => '', 'value' => 'token', 'httpOnly' => true }])
  end

  it 'should omit content', sinatra: true do
    log = with_page_with_har(record_har_content: :omit) do |page|
      page.goto("#{server_prefix}/har.html")
      page.evaluate("() => fetch('/pptr.png').then(r => r.arrayBuffer())")
    end

    entry = log['entries'].first
    expect(entry.dig(*%w(response content text))).to be_nil
  end

  it 'should omit content legacy', sinatra: true do
    log = with_page_with_har(record_har_omit_content: true) do |page|
      page.goto("#{server_prefix}/har.html")
      page.evaluate("() => fetch('/pptr.png').then(r => r.arrayBuffer())")
    end

    entry = log['entries'].first
    expect(entry.dig(*%w(response content text))).to be_nil
  end

  it 'should filter by glob', sinatra: true do
    log = with_page_with_har(baseURL: server_prefix, record_har_url_filter: '/*.css') do |page|
      page.goto('/har.html')
    end
    expect(log['entries'].count).to eq(1)
    expect(log['entries'].first['request']['url']).to end_with('/one-style.css')
  end

  it 'should filter by regexp', sinatra: true do
    log = with_page_with_har(record_har_url_filter: /HAR.X?HTML/i) do |page|
      page.goto("#{server_prefix}/har.html")
    end
    expect(log['entries'].count).to eq(1)
    expect(log['entries'].first['request']['url']).to end_with('/har.html')
  end

  it 'should have different hars for concurrent contexts' do
    log1 = nil
    log0 = with_page_with_har do |page0|
      page0.goto('data:text/html,<title>Zero</title>')
      page0.wait_for_load_state(state: 'domcontentloaded')

      log1 = with_page_with_har do |page1|
        page1.goto('data:text/html,<title>One</title>')
        page1.wait_for_load_state(state: 'domcontentloaded')
      end
    end

    expect(log0['pages'].count).to eq(1)
    expect(log0['pages'].first['title']).to eq('Zero')
    expect(log1['pages'].count).to eq(1)
    expect(log1['pages'].first['title']).to eq('One')
    expect(log0['pages'].first['id']).not_to eq(log1['pages'].first['id'])
  end

  it 'should return server address directly from response', sinatra: true do
    with_page do |page|
      response = page.goto(server_empty_page)
      addr = response.server_addr
      expect(addr['ipAddress']).to match(/^127\.0\.0\.1|\[::1\]/)
      expect(addr['port']).to eq(server_port)
    end
  end

  it 'should return http version from response', sinatra: true do
    with_page do |page|
      response = page.goto(server_empty_page)
      expect(response.http_version).to eq('HTTP/1.1')
    end
  end

  # https://github.com/microsoft/playwright/blob/v1.60.0/tests/library/har.spec.ts
  describe 'tracing.startHar' do
    it 'should record a HAR with options', sinatra: true do
      Dir.mktmpdir do |dir|
        har_path = File.join(dir, 'tracing.har')

        with_context do |context|
          context.tracing.start_har(har_path, mode: 'minimal', urlFilter: '**/one-style.css')
          page = context.new_page
          page.goto("#{server_prefix}/one-style.html")
          context.tracing.stop_har
        end

        log = parse_har_file(har_path)
        urls = log['entries'].map { |entry| entry['request']['url'] }
        expect(urls).to eq(["#{server_prefix}/one-style.css"])
        expect(log['entries'][0]['request']['bodySize']).to eq(-1)
      end
    end

    it 'should record a zipped HAR for APIRequestContext', sinatra: true do
      Dir.mktmpdir do |dir|
        request = playwright.request.new_context
        har_path = File.join(dir, 'tracing.har.zip')
        request.tracing.start_har(har_path, content: 'attach')
        request.get("#{server_prefix}/simple.json")
        request.tracing.stop_har
        request.dispose

        resources = parse_har_zip(har_path)
        log = JSON.parse(resources['har.har'])['log']
        expect(log['entries'].any? { |entry| entry['request']['url'] == "#{server_prefix}/simple.json" }).to eq(true)
      end
    end

    it 'HA-066 should record a HAR with resourcesDir', sinatra: true do
      Dir.mktmpdir do |dir|
        har_path = File.join(dir, 'tracing.har')
        resources_dir = File.join(dir, 'har-resources')

        with_context do |context|
          Dir.chdir(dir) do
            context.tracing.start_har('tracing.har', content: 'attach', resourcesDir: 'har-resources')
          end
          page = context.new_page
          page.goto("#{server_prefix}/one-style.html")
          context.tracing.stop_har
        end

        log = parse_har_file(har_path)
        style_entry = log['entries'].find { |entry| entry['request']['url'].end_with?('/one-style.css') }
        sha1 = style_entry.dig('response', 'content', '_file')
        expect(sha1).to be_truthy

        resource_path = File.join(File.dirname(har_path), sha1)
        expect(resource_path).to start_with(resources_dir + File::SEPARATOR)
        expect(File.exist?(resource_path)).to eq(true)
        expect(File.read(resource_path)).to include('pink')
      end
    end

    it 'should reject resourcesDir together with a .zip har file' do
      Dir.mktmpdir do |dir|
        with_context do |context|
          har_path = File.join(dir, 'tracing.har.zip')
          resources_dir = File.join(dir, 'har-resources')

          expect {
            context.tracing.start_har(har_path, content: 'attach', resourcesDir: resources_dir)
          }.to raise_error(/resourcesDir option is not compatible with a \.zip har file/)
        end
      end
    end
  end
end

# https://github.com/microsoft/playwright/blob/v1.63.0/tests/library/har.spec.ts
RSpec.describe 'HAR context lifecycle', sinatra: true do
  it 'should close the context when saving the har fails' do
    Dir.mktmpdir do |dir|
      blocker = File.join(dir, 'not-a-directory')
      File.write(blocker, 'data')
      context = browser.new_context(record_har_path: File.join(blocker, 'test.har'))
      page = context.new_page
      page.goto(server_empty_page)
      closed = Concurrent::Promises.resolvable_future
      context.on('close', -> { closed.fulfill(true) })
      expect { context.close }.to raise_error(/ENOTDIR|ENOENT|EEXIST/)
      expect(closed.value!(5)).to eq(true)
      context.close
    end
  end

  it 'should exclude API request' do
    Dir.mktmpdir do |dir|
      path = File.join(dir, 'browser.har')
      with_context(record_har_path: path) do |context|
        page = context.new_page
        page.goto(server_empty_page)
        page.request.get("#{server_prefix}/simple.json")
      end
      urls = JSON.parse(File.read(path))['log']['entries'].map { |entry| entry['request']['url'] }
      expect(urls).to eq([server_empty_page])
    end
  end

  it 'should record nameless API request cookies', annotation: { type: 'issue', description: 'https://github.com/microsoft/playwright/issues/43155' } do
    Dir.mktmpdir do |dir|
      path = File.join(dir, 'request.har')
      with_context do |context|
        context.request.tracing.start_har(path)
        context.request.get("#{server_prefix}/simple.json", headers: { 'cookie' => 'nameless; other=val' })
        context.request.tracing.stop_har
      end
      log = JSON.parse(File.read(path))['log']
      expect(log['entries'][0]['request']['cookies']).to eq([
        { 'name' => '', 'value' => 'nameless' },
        { 'name' => 'other', 'value' => 'val' },
      ])
    end
  end

  it 'should record a HAR for a context APIRequestContext' do
    sinatra.post('/simple.json') do
      content_type :json
      '{"foo":"bar"}'
    end
    Dir.mktmpdir do |dir|
      path = File.join(dir, 'request.har')
      with_context do |context|
        context.request.tracing.start_har(path)
        page = context.new_page
        page.goto(server_empty_page)
        context.request.post("#{server_prefix}/simple.json", data: { foo: 'bar' })
        context.request.tracing.stop_har
      end
      entries = JSON.parse(File.read(path))['log']['entries']
      expect(entries.size).to eq(1)
      expect(entries.first['request']['url']).to eq("#{server_prefix}/simple.json")
      expect(entries.first['request']['method']).to eq('POST')
      expect(entries.first['response']['status']).to eq(200)
    end
  end
end

# https://github.com/microsoft/playwright/blob/main/tests/library/har.spec.ts
RSpec.describe 'har' do
  it 'records and replays a relative HAR after changing directories', sinatra: true do
    Dir.mktmpdir do |dir|
      Dir.chdir(dir) do
        with_context(record_har_path: 'relative.har') do |context|
          context.new_page.goto(server_empty_page)
        end
        expect(File.exist?('relative.har')).to be(true)
        with_page do |page|
          page.route_from_har('relative.har')
          expect(page.goto(server_empty_page).status).to eq(200)
        end
      end
    end
  end
end

# https://github.com/microsoft/playwright/blob/main/tests/library/har.spec.ts
RSpec.describe 'har', sinatra: true do
  # The Ruby API cannot intercept the driver's internalBody promise. Verify the
  # exported content for both pages immediately after their fetches complete.
  it 'HA-115 should include response bodies from both pages when flushing' do
    urls = %w[/body-1 /body-2].map do |path|
      url = "#{server_prefix}#{path}"
      sinatra.get(path) { content_type 'text/plain'; url }
      url
    end
    Dir.mktmpdir do |dir|
      path = File.join(dir, 'tracing.har')
      with_context do |context|
        pages = 2.times.map { context.new_page.tap { |page| page.goto(server_empty_page) } }
        context.tracing.start_har(path)
        pages.zip(urls).each do |page, url|
          page.evaluate('url => fetch(url).then(response => response.text())', arg: url)
        end
        context.tracing.stop_har
        entries = JSON.parse(File.read(path)).dig('log', 'entries')
        expect(entries.map { |e| e.dig('response', 'content', 'text') }).to eq(urls)
      end
    end
  end
end

# https://github.com/microsoft/playwright/blob/main/tests/library/har.spec.ts
RSpec.describe 'har', sinatra: true do
  it 'resolves the HAR update path before the working directory changes' do
    Dir.mktmpdir do |dir|
      with_context do |context|
        Dir.chdir(dir) { context.route_from_har('update.har', update: true, updateContent: 'embed') }
        context.new_page.goto(server_empty_page)
      end
      entries = JSON.parse(File.read(File.join(dir, 'update.har'))).dig('log', 'entries')
      expect(entries.first.dig('request', 'url')).to eq(server_empty_page)
    end
  end
end
