require 'spec_helper'

# https://github.com/microsoft/playwright/blob/main/tests/page/page-goto.spec.ts
RSpec.describe 'page-goto' do
  it 'NA-097 should navigate while a new service worker takes over', sinatra: true do
    skip 'https://issues.chromium.org/issues/589233823' if chromium?

    version = 0
    sinatra.get('/sw.js') do
      content_type 'text/javascript'
      version += 1
      <<~JS
        // version #{version}
        let release;
        self.addEventListener('install', () => self.skipWaiting());
        self.addEventListener('fetch', event => event.respondWith(fetch(event.request)));
        self.addEventListener('message', event => {
          if (event.data === 'hold') {
            event.waitUntil(new Promise(f => release = f));
            return;
          }
          const end = Date.now() + 500;
          while (Date.now() < end) {}
          release();
        });
      JS
    end
    with_page do |page|
      page.goto(server_empty_page)
      registration = page.evaluate_handle(<<~JS)
        async () => {
          await navigator.serviceWorker.register('/sw.js');
          const registration = await navigator.serviceWorker.ready;
          registration.active.postMessage('hold');
          return registration;
        }
      JS
      registration.evaluate('r => r.update()')
      page.wait_for_function('r => r.waiting', arg: registration, timeout: 5000)
      registration.evaluate("r => r.active.postMessage('release')")
      page.goto("#{server_prefix}/title.html")
      expect(page.title).to eq('Woof-Woof')
    end
  end
end

# https://github.com/microsoft/playwright/blob/main/tests/page/page-goto.spec.ts
RSpec.describe 'page-goto', sinatra: true do
  before do
    second = "#{server_cross_process_prefix}/redirect2"
    target = server_empty_page
    sinatra.get('/redirect1') { redirect second }
    sinatra.get('/redirect2') { redirect target }
  end

  # The Sinatra fixture listens on IPv4. Serve the third origin on IPv6.
  def with_visited_sites
    begin
      server = TCPServer.new('::1', server_port)
    rescue SocketError, Errno::EADDRNOTAVAIL, Errno::EAFNOSUPPORT
      skip 'IPv6 loopback is unavailable'
    end
    third = "http://[::1]:#{server.addr[1]}"
    # WebKit can open a speculative socket before sending the navigation on another one.
    clients = []
    thread = Thread.new do
      loop do
        clients << Thread.new(server.accept) do |socket|
          request = socket.gets
          next unless request
          while (line = socket.gets)
            break if line == "\r\n"
          end
          status = request.include?(' /redirect1 ') ? "302 Found\r\nLocation: #{server_cross_process_prefix}/redirect2" : '200 OK'
          socket.write("HTTP/1.1 #{status}\r\nContent-Type: text/html\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
        ensure
          socket.close
        end
      end
    end
    with_page do |page|
      [server_prefix, server_cross_process_prefix, third].each { |site| page.goto("#{site}/empty.html").finished }
      yield page, third
    end
  ensure
    thread&.kill&.join
    clients&.each { |client| client.kill.join }
    server&.close
  end

  it 'NA-098 should work with redirect chain through visited sites' do
    with_visited_sites do |page, third|
      expect(page.goto("#{third}/redirect1").status).to eq(200)
      expect(page.url).to eq(server_empty_page)
    end
  end

  it 'NA-099 should fail request of a canceled cross-process navigation' do
    started = Concurrent::Promises.resolvable_future
    finish = Concurrent::Promises.resolvable_future
    sinatra.get('/hang.html') { started.fulfill(true); finish.value!(10); '' }
    with_page do |page|
      url = "#{server_cross_process_prefix}/hang.html"
      page.goto(server_empty_page)
      navigation = nil
      request = page.expect_event('requestfailed', timeout: 7000) do
        navigation = Concurrent::Promises.future { page.goto(url) }
        started.value!(5)
        page.goto("#{server_prefix}/title.html")
      end
      expect(request.url).to eq(url)
      expect { navigation.value! }.to raise_error(Playwright::Error)
    ensure
      finish.fulfill(true)
    end
  end

  def expect_redirect_chain(page, origin)
    urls = ["#{origin}/redirect1", "#{server_cross_process_prefix}/redirect2", server_empty_page]
    finished = []
    failed = []
    page.on('requestfinished', ->(request) { finished << request.url })
    page.on('requestfailed', ->(request) { failed << request.url })
    request = page.goto(urls.first).request
    chain = []
    while request
      chain.unshift(request)
      request = request.redirected_from
    end
    expect(chain.map(&:url)).to eq(urls)
    expect(chain.map { |r| r.response.status }).to eq([302, 302, 200])
    Timeout.timeout(5) { sleep 0.05 until (urls - finished).empty? }
    expect(failed).to be_empty
  end

  it 'NA-100 should report cross-process redirect chain back to the initial site' do
    with_page do |page|
      page.goto("#{server_cross_process_prefix}/empty.html").finished
      page.goto("#{server_prefix}/title.html").finished
      expect_redirect_chain(page, server_prefix)
    end
  end

  [false, true].each do |with_route|
    it "NA-101 should report cross-process redirect chain through visited sites#{' with route' if with_route}" do
      with_visited_sites do |page, third|
        routed = []
        if with_route
          page.route('**/*', ->(route, _) { routed << route.request.url; route.continue })
        end
        expect_redirect_chain(page, third)
        expect(routed).to eq(["#{third}/redirect1"]) if with_route
      end
    end
  end
end
