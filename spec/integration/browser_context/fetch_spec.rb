# https://github.com/microsoft/playwright/blob/main/tests/browsercontext-fetch.spec.ts
RSpec.describe 'fetch', sinatra: true do
  it 'fetch should work' do
    with_context do |context|
      response = context.request.fetch("#{server_prefix}/simple.json")
      expect(response.url).to eq("#{server_prefix}/simple.json")
      expect(response.status).to eq(200)
      expect(response.headers['content-type']).to eq('application/json')
      expect(response.text).to eq("{\"foo\": \"bar\"}\n")
    end
  end

  it 'should add session cookies to request' do
    promise = Concurrent::Promises.resolvable_future
    sinatra.get('/simple.json') do
      promise.fulfill(request.env['HTTP_COOKIE'])
    end

    with_context do |context|
      context.add_cookies([
        {
          name: 'username',
          value: 'John Doe',
          domain: '127.0.0.1',
          path: '/',
          expires: -1,
          httpOnly: false,
          secure: false,
          sameSite: 'Lax',
        },
      ])

      context.request.get("http://127.0.0.1:#{server_port}/simple.json")
    end
    expect(promise.value!).to eq('username=John Doe')
  end

  SINATRA_MAP = {
    fetch: :get,
    delete: :delete,
    get: :get,
    head: :head,
    patch: :patch,
    post: :post,
    put: :put,
  }.freeze
  %i(fetch delete get head patch post put).each do |http_method|
    it "#{http_method} should support params passed as object (Hash)" do
      promise = Concurrent::Promises.resolvable_future
      sinatra.send(SINATRA_MAP[http_method], '/empty.html') do
        promise.fulfill(params.dup)
      end

      response = with_context do |context|
        context.request.send(
          http_method,
          "#{server_empty_page}?p1[]=foo",
          params: { "p1[]": 'v1', парам2: 'знач2'},
        )
      end

      params = promise.value!
      expect(params['p1']).to eq(['foo', 'v1'])
      expect(params['парам2']).to eq('знач2')

      response_query = URI(response.url).query
      response_params = Rack::Utils.parse_nested_query(response_query)
      expect(response_params['p1']).to eq(['foo', 'v1'])
      expect(response_params['парам2']).to eq('знач2')
    end

    it "#{http_method} should support params passed as string" do
      promise = Concurrent::Promises.resolvable_future
      sinatra.send(SINATRA_MAP[http_method], '/empty.html') do
        promise.fulfill(params.dup)
      end

      response = with_context do |context|
        context.request.send(
          http_method,
          "#{server_empty_page}?param1[]=foo",
          params: '?param1[]=value1&param1[]=value2&парам2=знач2',
        )
      end

      params = promise.value!
      expect(params['param1']).to eq(['foo', 'value1', 'value2'])
      expect(params['парам2']).to eq('знач2')

      response_query = URI(response.url).query
      response_params = Rack::Utils.parse_nested_query(response_query)
      expect(response_params['param1']).to eq(['foo', 'value1', 'value2'])
      expect(response_params['парам2']).to eq('знач2')
    end

    it "#{http_method} should append string params to the URL query", annotation: { type: 'issue', description: 'https://github.com/microsoft/playwright/issues/43210' } do
      # Ruby accepts a query string only with the leading '?'; URLSearchParams is JavaScript-only.
      request_url = Concurrent::Promises.resolvable_future
      sinatra.send(SINATRA_MAP[http_method], '/empty.html') do
        request_url.fulfill(request.fullpath)
        ''
      end

      with_context do |context|
        context.request.send(http_method, "#{server_empty_page}?page=2", params: '?q=cat')
      end
      expect(request_url.value!(5)).to eq('/empty.html?page=2&q=cat')
    end

    it "#{http_method} should support failOnStatusCode" do
      with_context do |context|
        expect {
          context.request.send(http_method, "#{server_prefix}/docs-not-exist.html", failOnStatusCode: true)
        }.to raise_error(/404 Not Found/)
      end
    end
  end

  it 'should follow redirects' do
    promise = Concurrent::Promises.resolvable_future
    sinatra.get('/redirect1') { redirect '/redirect2' }
    sinatra.get('/redirect2') { redirect '/simple.json' }
    sinatra.get('/simple.json') do
      promise.fulfill(request.env['HTTP_COOKIE'])
      { foo: :bar }.to_json
    end

    with_context do |context|
      context.add_cookies([
        {
          name: 'username',
          value: 'John Doe',
          domain: '127.0.0.1',
          path: '/',
          expires: -1,
          httpOnly: false,
          secure: false,
          sameSite: 'Lax',
        }
      ])

      response = context.request.get("http://127.0.0.1:#{server_port}/redirect1")
      expect(response.url).to eq("http://127.0.0.1:#{server_port}/simple.json")
      expect(response.json).to eq({ 'foo' => 'bar' })
    end
  end

  it 'should throw an error when maxRedirects is exceeded' do
    sinatra.get('/redirect1') { redirect '/redirect2' }
    sinatra.get('/redirect2') { redirect '/redirect3' }
    sinatra.get('/redirect3') { redirect '/redirect4' }
    sinatra.get('/redirect4') { redirect '/simple.json' }

    with_context do |context|
      expect {
        context.request.get("#{server_prefix}/redirect1", maxRedirects: 3)
      }.to raise_error(/Max redirect count exceeded/)
    end
  end

  it 'should not follow redirects when maxRedirects is set to 0' do
    sinatra.get('/redirect1') { redirect '/simple.json' }

    with_context do |context|
      response = context.request.get("#{server_prefix}/redirect1", maxRedirects: 0)
      expect(response.headers['location']).to include('/simple.json')
      expect(response.status).to eq(302)
    end
  end

  it 'should throw an error when maxRedirects is less than 0' do
    sinatra.get('/redirect1') { redirect '/simple.json' }

    with_context do |context|
      expect {
        context.request.get("#{server_prefix}/redirect1", maxRedirects: -1)
      }.to raise_error(/'maxRedirects' should be greater than or equal to '0'/)
    end
  end

  it 'should work with http credentials' do
    sinatra.use Rack::Auth::Basic do |username, password|
      username == 'user' && password == 'pass'
    end

    with_context do |context|
      response = context.request.get(server_empty_page)
      expect(response.status).to eq(401)

      auth_header = "Basic #{Base64.strict_encode64('user:pass')}"
      response = context.request.get(server_empty_page, headers: { 'Authorization' => auth_header })
      expect(response.status).to eq(200)
    end
  end

  it 'should return error with wrong credentials' do
    sinatra.use Rack::Auth::Basic do |username, password|
      username == 'user' && password == 'pass'
    end

    with_context do |context|
      auth_header = "Basic #{Base64.strict_encode64('user:wrone')}"
      response = context.request.get(server_empty_page, headers: { 'Authorization' => auth_header })
      expect(response.status).to eq(401)
    end
  end

  # https://github.com/microsoft/playwright/blob/v1.63.0/tests/library/browsercontext-fetch.spec.ts
  it 'should support multiple httpCredentials' do
    sinatra.use Rack::Auth::Basic do |username, password|
      username == 'user1' && password == 'pass1'
    end
    with_context(httpCredentials: [
      { username: 'user1', password: 'pass1', origin: server_prefix },
      { username: 'user2', password: 'pass2', origin: server_cross_process_prefix },
    ]) do |context|
      expect(context.request.get(server_empty_page).status).to eq(200)
      expect(context.request.get("#{server_cross_process_prefix}/empty.html").status).to eq(401)
    end
  end

  it 'should support HTTPCredentials.sendImmediately for newContext' do
    # https://github.com/microsoft/playwright/issues/30534

    sinatra.use Rack::Auth::Basic do |username, password|
      username == 'user' && password == 'pass'
    end

    with_context(httpCredentials: { username: 'user', password: 'pass', origin: server_cross_process_prefix, send: :always }) do |context|
      response = context.request.get("#{server_cross_process_prefix}/empty.html")
      expect(response.status).to eq(200)

      # Not sent to another origin.
      response = context.request.get("#{server_prefix}/empty.html")
      expect(response.status).to eq(401)
    end
  end

  it 'should support HTTPCredentials.sendImmediately for browser.newPage' do
    # https://github.com/microsoft/playwright/issues/30534

    sinatra.use Rack::Auth::Basic do |username, password|
      username == 'user' && password == 'pass'
    end

    with_page(httpCredentials: { username: 'user', password: 'pass', origin: server_cross_process_prefix, send: :always }) do |page|
      response = page.request.get("#{server_cross_process_prefix}/empty.html")
      expect(response.status).to eq(200)

      # Not sent to another origin.
      response = page.request.get("#{server_prefix}/empty.html")
      expect(response.status).to eq(401)
    end
  end

  %i(delete get head patch post put).each do |http_method|
    it "#{http_method} should support post data" do
      promise = Concurrent::Promises.resolvable_future
      sinatra.send(http_method, '/simple.json') do
        promise.fulfill([
          request.request_method,
          request.body.read,
          request.url,
        ])
      end

      with_context do |context|
        response = context.request.send(http_method, "#{server_prefix}/simple.json", data: 'My request')
        expect(response.status).to eq(200)
      end

      expect(promise.value!).to eq([
        http_method.to_s.upcase,
        'My request',
        "#{server_prefix}/simple.json",
      ])
     end
  end

  it 'should add default headers' do
    promise = Concurrent::Promises.resolvable_future
    sinatra.get('/empty.html') do
      promise.fulfill(request.env)
      ''
    end

    with_page do |page|
      page.request.get(server_empty_page)
      headers = promise.value!
      expect(headers['HTTP_ACCEPT']).to eq('*/*')
      user_agent = page.evaluate('() => navigator.userAgent')
      expect(headers['HTTP_USER_AGENT']).to eq(user_agent)
      expect(headers['HTTP_ACCEPT_ENCODING']).to eq('gzip,deflate,br')
    end
  end

  it 'should send content-length' do
    promise = Concurrent::Promises.resolvable_future
    sinatra.post('/empty.html') do
      promise.fulfill(request.env)
      ''
    end

    with_context do |context|
      context.request.post(server_empty_page, data: (0..255).to_a.pack('C*'))
    end

    headers = promise.value!
    expect(headers['CONTENT_LENGTH']).to eq('256')
    expect(headers['CONTENT_TYPE']).to eq('application/octet-stream')
  end

  it 'should allow to override default headers' do
    promise = Concurrent::Promises.resolvable_future
    sinatra.post('/empty.html') do
      promise.fulfill(request.env)
      ''
    end

    with_context do |context|
      headers = {
        'User-Agent' => 'Playwright',
        'Accept' => 'text/html',
        'Accept-Encoding' => 'br',
      }
      context.request.post(server_empty_page, headers: headers)
    end

    headers = promise.value!
    expect(headers['HTTP_ACCEPT']).to eq('text/html')
    expect(headers['HTTP_USER_AGENT']).to eq('Playwright')
    expect(headers['HTTP_ACCEPT_ENCODING']).to eq('br')
  end

  it 'should support timeout option' do
    sinatra.get('/slow') do
      sleep 10
      'SLOW'
    end

    with_context do |context|
      expect {
        context.request.get("#{server_prefix}/slow", timeout: 10)
      }.to raise_error(/Timeout 10ms exceeded/)
    end
  end

  it 'should support a timeout of 0' do
    sinatra.get('/slow') do
      sleep 1
      'done'
    end

    with_context do |context|
      Timeout.timeout(2) do
        response = context.request.get("#{server_prefix}/slow", timeout: 0)
        expect(response.text).to eq('done')
      end
    end
  end

  it 'should dispose' do
    with_context do |context|
      response = context.request.get("#{server_prefix}/simple.json")
      expect(response.json).to eq({ 'foo' => 'bar' })
      response.dispose
      expect {
        response.body
      }.to raise_error(/Response has been disposed/)
    end
  end

  it 'should dispose when context closes' do
    response = with_context do |context|
      context.request.get("#{server_prefix}/simple.json")
    end
    expect {
      response.body
    }.to raise_error(/Response has been disposed/)
  end

  it 'should support application/x-www-form-urlencoded' do
    promise = Concurrent::Promises.resolvable_future
    sinatra.post('/empty.html') do
      promise.fulfill([
        request.request_method,
        request.env['CONTENT_TYPE'],
        request.body.read,
      ])
      ''
    end

    with_context do |context|
      context.request.post(server_empty_page,
        form: {
          first_name: 'John',
          last_name: 'Doe',
          file: 'f.js',
        })
    end

    request_method, content_type, body = promise.value!
    expect(request_method).to eq('POST')
    expect(content_type).to eq('application/x-www-form-urlencoded')
    expect(body.split('&')).to contain_exactly(
      'first_name=John',
      'last_name=Doe',
      'file=f.js',
    )
  end

  it 'should encode to application/json by default' do
    promise = Concurrent::Promises.resolvable_future
    sinatra.post('/empty.html') do
      promise.fulfill([
        request.request_method,
        request.env['CONTENT_TYPE'],
        request.body.read,
      ])
      ''
    end

    with_context do |context|
      context.request.post(server_empty_page,
        data: {
          first_name: 'John',
          last_name: 'Doe',
          file: 'f.js',
        })
    end

    request_method, content_type, body = promise.value!
    expect(request_method).to eq('POST')
    expect(content_type).to eq('application/json')
    json = JSON.parse(body)
    expect(json['first_name']).to eq('John')
    expect(json['last_name']).to eq('Doe')
    expect(json['file']).to eq('f.js')
  end

  it 'should support multipart/form-data' do
    promise = Concurrent::Promises.resolvable_future
    sinatra.post('/empty.html') do
      promise.fulfill([
        request.request_method,
        request.env['CONTENT_TYPE'],
        Rack::Multipart.parse_multipart(request.env),
      ])
      ''
    end

    with_context do |context|
      context.request.post(server_empty_page,
        multipart: {
          first_name: 'John',
          last_name: 'Doe',
          file: {
            name: 'f.js',
            mimeType: 'text/javascript',
            buffer: "var x = 10;\r\n;console.log(x);"
          },
        })

      request_method, content_type, multipart = promise.value!
      expect(request_method).to eq('POST')
      expect(content_type).to start_with('multipart/form-data')
      expect(multipart['first_name']).to eq('John')
      expect(multipart['last_name']).to eq('Doe')
      expect(multipart['file'][:tempfile].read).to eq("var x = 10;\r\n;console.log(x);")
    end
  end

  it 'should escape quotes and newlines in multipart field and file names', annotation: { type: 'issue', description: 'https://github.com/microsoft/playwright/issues/43422' } do
    body_received = Concurrent::Promises.resolvable_future
    sinatra.post('/empty.html') do
      body_received.fulfill(request.body.read)
      ''
    end

    with_context do |context|
      context.request.post(server_empty_page,
        multipart: {
          "say\"hi\nthere" => 'v1',
          'file' => { name: "report \"final\"\r\n.txt", mimeType: 'text/plain', buffer: 'hello' },
        })
    end
    headers = body_received.value!(5).split("\r\n").select { |line| line.start_with?('content-disposition') }
    expect(headers).to eq([
      'content-disposition: form-data; name="say%22hi%0D%0Athere"',
      'content-disposition: form-data; name="file"; filename="report %22final%22%0D%0A.txt"',
    ])
  end

  it 'should not work after context dispose', sinatra: true do
    with_context do |context|
      context.close(reason: 'Test ended.')
      expect {
        context.request.get(server_empty_page)
      }.to raise_error(/Test ended/)
    end
  end

  # https://github.com/microsoft/playwright/blob/release-1.64/tests/library/browsercontext-fetch.spec.ts
  it 'page.request.addCookies should add cookies to the browser context', sinatra: true do
    with_page do |page|
      page.request.add_cookies([
        { name: 'a', value: 'b', url: server_empty_page },
        { name: 'c', value: 'd', domain: 'localhost', path: '/', expires: Time.now.to_f + 3600 },
      ])
      expect(page.context.cookies.map { |c| c.values_at('name', 'value') }.sort).to eq([%w[a b], %w[c d]])
      sinatra.get('/echo-cookie') { request.env['HTTP_COOKIE'] }
      expect(page.context.request.get("#{server_prefix}/echo-cookie").text.split(';').map(&:strip).sort).to eq(%w[a=b c=d])
      page.goto(server_empty_page)
      expect(page.evaluate('() => document.cookie').split(';').map(&:strip).sort).to eq(%w[a=b c=d])
    end
  end

  it 'page.request.cookies should return browser context cookies', sinatra: true do
    with_page do |page|
      page.context.add_cookies([
        { name: 'a', value: 'b', url: server_empty_page },
        { name: 'c', value: 'd', domain: 'example.com', path: '/' },
      ])
      expect(page.request.cookies.map { |c| c['name'] }.sort).to eq(%w[a c])
      expect(page.request.cookies(urls: server_empty_page).map { |c| c['name'] }).to eq(['a'])
      expect(page.request.cookies(urls: server_empty_page)).to eq(page.context.cookies(urls: server_empty_page))
    end
  end

  it 'page.request.clearCookies should clear browser context cookies', sinatra: true do
    with_page do |page|
      page.context.add_cookies([
        { name: 'a', value: 'b', url: server_empty_page },
        { name: 'c', value: 'd', url: server_empty_page },
      ])
      page.request.clear_cookies(name: 'a')
      expect(page.context.cookies.map { |c| c['name'] }).to eq(['c'])
      page.request.clear_cookies
      expect(page.context.cookies).to eq([])
      sinatra.get('/echo-cookie') { request.env['HTTP_COOKIE'] || '<none>' }
      expect(page.request.get("#{server_prefix}/echo-cookie").text).to eq('<none>')
    end
  end

end

# https://github.com/microsoft/playwright/blob/main/tests/library/browsercontext-fetch.spec.ts
RSpec.describe 'browsercontext-fetch', sinatra: true do
  it 'FE-119 should work with setHTTPCredentials' do
    sinatra.use Rack::Auth::Basic do |username, password|
      username == 'user' && password == 'pass'
    end
    with_context do |context|
      expect(context.request.get(server_empty_page).status).to eq(401)
      context.set_http_credentials({ username: 'user', password: 'pass' })
      expect(context.request.get(server_empty_page).status).to eq(200)
    end
  end
end

# https://github.com/microsoft/playwright/blob/main/tests/library/browsercontext-fetch.spec.ts
RSpec.describe 'browsercontext-fetch', sinatra: true do
  it 'FE-116 should handle cookies on redirects' do
    seen = []
    sinatra.get('/redirect1') do
      seen << request.env['HTTP_COOKIE']
      headers 'Set-Cookie' => 'r1=v1;SameSite=Lax'
      redirect '/a/b/redirect2', 301
    end
    sinatra.get('/a/b/redirect2') do
      seen << request.env['HTTP_COOKIE']
      headers 'Set-Cookie' => 'r2=v2;SameSite=Lax'
      redirect '/title.html'
    end
    sinatra.get('/title.html') { seen << request.env['HTTP_COOKIE']; '' }
    with_context do |context|
      2.times { context.request.get("#{server_prefix}/redirect1") }
      expect(seen.first(4)).to eq([nil, 'r1=v1', 'r1=v1', 'r1=v1'])
      expect(seen[4].split(';').map(&:strip).sort).to eq(%w[r1=v1 r2=v2])
      expect(seen.last).to eq('r1=v1')
      expect(context.cookies.map { |c| c.values_at('name', 'path', 'sameSite') }).to match_array([['r1', '/', 'Lax'], ['r2', '/a/b', 'Lax']])
    end
  end

  it 'FE-170 should support SameSite cookie attribute over https', tls: :server_only do
    sinatra.get('/empty.html') do
      headers 'Set-Cookie' => "SID=2022; Path=/; Secure; SameSite=#{params['policy']}"
      ''
    end
    with_context(ignoreHTTPSErrors: true) do |context|
      %w[None Lax Strict].each do |policy|
        context.request.get("#{server_empty_page}?policy=#{policy}")
        expect(context.cookies.first['sameSite']).to eq(policy)
      end
    end
  end

  it 'FE-173 should support set-cookie with SameSite and without Secure attribute over HTTP' do
    sinatra.get('/empty.html') do
      headers 'Set-Cookie' => "SID=2022; Path=/; SameSite=#{params['policy']}"
      ''
    end
    with_page do |page|
      %w[None Lax Strict].each do |policy|
        page.request.get("#{server_empty_page}?policy=#{policy}")
        cookie = page.context.cookies.first
        if policy == 'None' && (chromium? || (webkit? && RUBY_PLATFORM.include?('linux')))
          expect(cookie).to be_nil
        else
          expect(cookie['sameSite']).to eq(policy)
        end
      end
    end
  end
end
