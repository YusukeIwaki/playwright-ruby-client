require 'spec_helper'

RSpec.describe 'client certificates', sinatra: true, tls: true do
  before { skip unless chromium? }

  it 'should validate input 1' do
    options = {
      ignoreHTTPSErrors: true,
      clientCertificates: [{ origin: 'test' }]
    }
    expect {
      with_context(**options) do |context|
        context.new_page
      end
    }.to raise_error(/None of cert, key, passphrase or pfx is specified/)
  end

  it 'should validate input 2' do
    kDummyFileName = '__filename'
    options = {
      ignoreHTTPSErrors: true,
      clientCertificates: [{
        origin: 'test',
        certPath: kDummyFileName,
        keyPath: kDummyFileName,
        pfxPath: kDummyFileName,
        passphrase: kDummyFileName,
      }]
    }
    expect {
      with_context(**options) do |context|
        context.new_page
      end
    }.to raise_error(/pfx is specified together with cert, key or passphrase/)
  end

  it 'should fail with no client certificates provided' do
    with_context(ignoreHTTPSErrors: true) do |context|
      page = context.new_page
      expect {
        page.goto(server_empty_page)
      }.to raise_error(/net::ERR_EMPTY_RESPONSE|net::ERR_CONNECTION_RESET|net::ERR_SOCKET_NOT_CONNECTED|The network connection was lost|Connection terminated unexpectedly/)
    end
  end

  def asset(path)
    File.join(__dir__, '../', 'assets', path)
  end

  it 'should fail with self-signed client certificates' do
    options = {
      ignoreHTTPSErrors: true,
      clientCertificates: [{
        origin: server_prefix,
        certPath: asset('client-certificates/client/self-signed/cert.pem'),
        keyPath: asset('client-certificates/client/self-signed/key.pem'),
      }]
    }
    with_context(**options) do |context|
      page = context.new_page
      begin
        response = page.goto(server_empty_page)
        expect(response.status).to eq(503)
        expect(page.content).to match(/self-signed certificate|Playwright client-certificate error/)
      rescue Playwright::Error => err
        expect(err.message).to match(/net::ERR_EMPTY_RESPONSE|The network connection was lost|Connection terminated unexpectedly/)
      end
    end
  end

  it 'should pass with trusted client certificates' do
    options = {
      ignoreHTTPSErrors: true,
      clientCertificates: [{
        origin: server_prefix,
        certPath: asset('client-certificates/client/trusted/cert.pem'),
        keyPath: asset('client-certificates/client/trusted/key.pem'),
      }]
    }
    with_context(**options) do |context|
      page = context.new_page
      page.goto("#{server_prefix}/one-style.html")
      expect(page.content).to include('hello, world!')
    end
  end

  it 'should pass with trusted client certificates in base64 format' do
    options = {
      ignoreHTTPSErrors: true,
      clientCertificates: [{
        origin: server_prefix,
        cert: Base64.encode64(File.read(asset('client-certificates/client/trusted/cert.pem'))),
        key: Base64.encode64(File.read(asset('client-certificates/client/trusted/key.pem'))),
      }]
    }
    with_context(**options) do |context|
      page = context.new_page
      page.goto("#{server_prefix}/one-style.html")
      expect(page.content).to include('hello, world!')
    end
  end

  it 'should pass with trusted client certificates in pfx format' do
    options = {
      ignoreHTTPSErrors: true,
      clientCertificates: [{
        origin: server_prefix,
        pfxPath: asset('client-certificates/client/trusted/cert.pfx'),
        passphrase: 'secure'
      }]
    }
    with_context(**options) do |context|
      page = context.new_page
      page.goto("#{server_prefix}/one-style.html")
      expect(page.content).to include('hello, world!')
    end
  end

  it 'should pass with trusted client certificates in pfx format with base64 encoded' do
    options = {
      ignoreHTTPSErrors: true,
      clientCertificates: [{
        origin: server_prefix,
        pfx: Base64.encode64(File.read(asset('client-certificates/client/trusted/cert.pfx'))),
        passphrase: 'secure'
      }]
    }
    with_context(**options) do |context|
      page = context.new_page
      page.goto("#{server_prefix}/one-style.html")
      expect(page.content).to include('hello, world!')
    end
  end

  it 'should throw a http error if the pfx passphrase is incorect' do
    options = {
      ignoreHTTPSErrors: true,
      clientCertificates: [{
        origin: server_prefix,
        pfxPath: asset('client-certificates/client/trusted/cert.pfx'),
        passphrase: 'this-password-is-incorrect'
      }]
    }

    expect {
      with_context(**options) do |context|
        page = context.new_page
      end
    }.to raise_error(/mac verify failure|PFX MAC verification failed/)
  end

  it 'should fail with matching certificates in legacy pfx format', skip: ENV['CI'] do
    options = {
      ignoreHTTPSErrors: true,
      clientCertificates: [{
        origin: server_prefix,
        pfxPath: asset('client-certificates/client/trusted/cert-legacy.pfx'),
        passphrase: 'secure'
      }]
    }
    expect {
      with_context(**options) do |context|
        page = context.new_page
      end
    }.to raise_error(/Unsupported TLS certificate/)
  end
end

# https://github.com/microsoft/playwright/blob/main/tests/library/client-certificates.spec.ts
RSpec.describe 'client-certificates', sinatra: true, tls: :server_only do
  let(:certificates) do
    dir = File.expand_path('../assets/client-certificates/client/trusted', __dir__)
    [{ origin: 'https://not-matching.com', certPath: File.join(dir, 'cert.pem'), keyPath: File.join(dir, 'key.pem') }]
  end

  let(:prefix) do
    webkit? && RUBY_PLATFORM.include?('darwin') ? server_prefix.sub('localhost', 'local.playwright') : server_prefix
  end

  it 'CC-015 should load non-matching origin with self-signed cert when ignoreHTTPSErrors is set' do
    sinatra.get('/hello.html') { '<html><body><div data-testid="message">hello</div></body></html>' }
    with_page(ignoreHTTPSErrors: true, clientCertificates: certificates) do |page|
      page.goto("#{prefix}/hello.html")
      expect(page.get_by_test_id('message').text_content).to eq('hello')
    end
  end

  it 'CC-042 should reject self-signed cert of non-matching origin by default' do
    count = 0
    sinatra.get('/empty.html') { count += 1; '' }
    with_page(clientCertificates: certificates) do |page|
      expect(page.goto("#{prefix}/empty.html").status).to eq(503)
      expect(page.get_by_text(/Playwright client-certificate error: self[- ]signed certificate/)).to be_visible
      expect(count).to eq(0)
    end
  end

  it 'CC-043 should reject request to server with self-signed cert by default' do
    count = 0
    sinatra.get('/data.json') { count += 1; '{}' }
    with_page(clientCertificates: certificates) do |page|
      page.route('http://localhost/empty.html', ->(route, _) { route.fulfill(body: '') })
      page.goto('http://localhost/empty.html')
      url = "#{prefix}/data.json"
      response = page.expect_response(url) do
        page.evaluate("url => fetch(url, { mode: 'no-cors' }).catch(() => {})", arg: url)
      end
      expect(response.status).to eq(503)
      expect(count).to eq(0)
    end
  end
end
