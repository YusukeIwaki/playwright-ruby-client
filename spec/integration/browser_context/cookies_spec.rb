require 'spec_helper'

# https://github.com/microsoft/playwright/blob/v1.65.1/tests/library/browsercontext-cookies.spec.ts
RSpec.describe 'BrowserContext#cookies' do
  it 'should only return cookies that apply to the url', annotation: { type: 'issue', description: 'https://github.com/microsoft/playwright/issues/43078' } do
    with_context do |context|
      context.add_cookies([
        { name: 'hostonly', value: 'v', domain: 'foo.com', path: '/api' },
        { name: 'subdomains', value: 'v', domain: '.foo.com', path: '/api' },
        { name: 'slash', value: 'v', domain: 'foo.com', path: '/foo/' },
      ])
      names = ->(url) { context.cookies(urls: url).map { |c| c['name'] }.sort }
      expect(names.call('http://foo.com/api')).to eq(%w[hostonly subdomains])
      expect(names.call('http://foo.com/api/x')).to eq(%w[hostonly subdomains])
      expect(names.call('http://foo.com/apiv2')).to eq([])
      expect(names.call('http://sub.foo.com/api')).to eq(['subdomains'])
      expect(names.call('http://notfoo.com/api')).to eq([])
      expect(names.call('http://foo.com/foo')).to eq([])
      expect(names.call('http://foo.com/foo/')).to eq(['slash'])
      expect(names.call('http://foo.com/foo/bar')).to eq(['slash'])
    end
  end
end

# https://github.com/microsoft/playwright/blob/main/tests/library/browsercontext-add-cookies.spec.ts
RSpec.describe 'browsercontext-add-cookies' do
  it 'CO-032 should set cookie with reasonable defaults', sinatra: true do
    with_context do |context|
      context.add_cookies([{ url: server_prefix, name: 'defaults', value: '123456' }])
      context.add_cookies([{ url: "#{server_prefix}/foo/bar", name: 'default-path', value: 'test' }])
      cookie = context.cookies.find { |item| item['name'] == 'default-path' }
      expect(cookie['path']).to eq('/foo')
      expect(context.cookies(urls: "#{server_prefix}/foo").map { |item| item['name'] }.sort).to eq(%w[default-path defaults])
    end
  end
end

# https://github.com/microsoft/playwright/blob/main/tests/library/browsercontext-cookies.spec.ts
RSpec.describe 'browsercontext-cookies' do
  { 'CO-006' => 'Strict', 'CO-007' => 'Lax' }.each do |id, policy|
    it %Q{#{id} should properly report "#{policy}" sameSite cookie}, sinatra: true do
      sinatra.get('/empty.html') { headers 'Set-Cookie' => "name=value;SameSite=#{policy}"; '' }
      with_page do |page|
        page.goto(server_empty_page)
        expect(page.context.cookies.map { |c| c['sameSite'] }).to eq([policy])
      end
    end
  end

  it 'CO-009 should get cookies from multiple urls' do
    with_context do |context|
      context.add_cookies([
        { url: 'https://foo.com', name: 'doggo', value: 'woofs', sameSite: 'None' },
        { url: 'https://bar.com', name: 'catto', value: 'purrs', sameSite: 'Lax' },
        { url: 'https://baz.com', name: 'birdo', value: 'tweets', sameSite: 'Lax' },
      ])
      cookies = context.cookies(urls: %w[https://foo.com https://baz.com])
      expect(cookies.map { |c| c.values_at('name', 'value', 'sameSite', 'secure') }).to match_array([
        ['birdo', 'tweets', 'Lax', true], ['doggo', 'woofs', 'None', true],
      ])
    end
  end

  it 'CO-010 should work with subdomain cookie' do
    with_context do |context|
      context.add_cookies([{ domain: '.foo.com', path: '/', name: 'doggo', value: 'woofs', sameSite: 'Lax', secure: true }])
      %w[https://foo.com https://sub.foo.com].each do |url|
        expect(context.cookies(urls: url)).to eq([{
          'name' => 'doggo', 'value' => 'woofs', 'domain' => '.foo.com', 'path' => '/',
          'expires' => -1, 'httpOnly' => false, 'secure' => true, 'sameSite' => 'Lax',
        }])
      end
    end
  end

  it 'CO-013 should return secure cookies based on HTTP(S) protocol' do
    with_context do |context|
      context.add_cookies([
        { url: 'https://foo.com', name: 'doggo', value: 'woofs', sameSite: 'Lax', secure: true },
        { url: 'http://foo.com', name: 'catto', value: 'purrs', sameSite: 'Lax', secure: false },
      ])
      both = context.cookies(urls: 'https://foo.com')
      expect(both.map { |c| c.values_at('name', 'sameSite', 'secure') }).to match_array([['doggo', 'Lax', true], ['catto', 'Lax', false]])
      expect(context.cookies(urls: 'http://foo.com/')).to eq(both.reject { |c| c['secure'] })
    end
  end
end

# https://github.com/microsoft/playwright/blob/main/tests/library/browsercontext-add-cookies.spec.ts
RSpec.describe 'browsercontext-add-cookies' do
  it 'CO-022 should set cookies with SameSite attribute and no secure attribute' do
    with_context do |context|
      context.add_cookies([nil, 'None', 'Lax', 'Strict'].map do |policy|
        { domain: 'foo.com', path: '/', name: "same-site-#{(policy || 'unset').downcase}", value: '1', sameSite: policy }.compact
      end)
      lax_default = chromium? || (webkit? && RUBY_PLATFORM.include?('linux'))
      expected = { 'same-site-unset' => lax_default ? 'Lax' : 'None', 'same-site-lax' => 'Lax', 'same-site-strict' => 'Strict' }
      expected['same-site-none'] = 'None' unless lax_default
      cookies = context.cookies(urls: ['https://foo.com'])
      expect(cookies.map { |c| c.values_at('name', 'sameSite') }.to_h).to eq(expected)
      expect(cookies).to all(include('secure' => false))
    end
  end

  it 'CO-033 should set a cookie with a path', sinatra: true do
    with_page do |page|
      page.goto("#{server_prefix}/grid.html")
      page.context.add_cookies([{ domain: 'localhost', path: '/grid.html', name: 'gridcookie', value: 'GRID', sameSite: 'Lax' }])
      expect(page.context.cookies.first).to include('sameSite' => 'Lax', 'path' => '/grid.html')
      expect(page.evaluate('document.cookie')).to eq('gridcookie=GRID')
      page.goto(server_empty_page)
      expect(page.evaluate('document.cookie')).to eq('')
      page.goto("#{server_prefix}/grid.html")
      expect(page.evaluate('document.cookie')).to eq('gridcookie=GRID')
    end
  end

  it 'CO-038 should set a cookie on a different domain', sinatra: true do
    with_page do |page|
      page.goto(server_empty_page)
      page.context.add_cookies([{ url: 'https://www.example.com', name: 'example-cookie', value: 'best', sameSite: 'Lax' }])
      expect(page.evaluate('document.cookie')).to eq('')
      expect(page.context.cookies(urls: 'https://www.example.com')).to eq([{
        'name' => 'example-cookie', 'value' => 'best', 'domain' => 'www.example.com',
        'path' => '/', 'expires' => -1, 'httpOnly' => false, 'secure' => true, 'sameSite' => 'Lax',
      }])
    end
  end
end
