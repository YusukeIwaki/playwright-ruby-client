require 'spec_helper'
# https://github.com/microsoft/playwright/blob/main/tests/page/page-request-fulfill.spec.ts
require 'chunky_png'

RSpec.describe 'Request.fulfill', sinatra: true do
  it 'should work' do
    with_page do |page|
      page.route('**/*', -> (route, _) {
        route.fulfill(
          status: 201,
          headers: { foo: 'bar' },
          contentType: 'text/html',
          body: 'Yo, page!')
      })

      response = page.goto(server_empty_page)
      expect(response.status).to eq(201)
      expect(response.headers['foo']).to eq('bar')
      expect(page.evaluate('() => document.body.textContent')).to eq('Yo, page!')
    end
  end

  it 'should work with status code 422', sinatra: true do
    with_page do |page|
      page.route('**/*', -> (route, _) {
        route.fulfill(
          status: 422,
          body: 'Yo, page!'
        )
      })

      response = page.goto(server_empty_page)
      expect(response.status).to eq(422)
      expect(page.evaluate('() => document.body.textContent')).to eq('Yo, page!')
    end
  end

  it 'RO-116 should fulfill json' do
    with_page do |page|
      page.goto(server_empty_page)
      cases = [{ bar: 'baz' }, 1, nil, false, 0, ''].map { |value| [{ json: value }, 'application/json'] }
      %w[content-type Content-Type].each do |name|
        cases << [{ json: { bar: 'baz' }, headers: { name => 'application/problem+json' } }, 'application/problem+json']
      end
      cases << [{ json: { bar: 'baz' }, headers: { 'Content-Type' => 'application/problem+json' }, contentType: 'text/plain' }, 'text/plain']

      cases.each do |options, content_type|
        page.route('**/data.json', ->(route, _) {
          headers = { 'foo' => 'bar' }.merge(options.fetch(:headers, {}))
          route.fulfill(**options.merge(status: 201, headers: headers))
        }, times: 1)
        body = nil
        response = page.expect_response('**/data.json') do
          body = page.evaluate("() => fetch('./data.json').then(r => r.text())")
        end
        expect(response.status).to eq(201)
        expect(response.headers['content-type']).to eq(content_type)
        expect(body).to eq(JSON.generate(options[:json]))
      end
    end
  end

  # https://github.com/microsoft/playwright/blob/v1.65.1/tests/page/page-request-fulfill.spec.ts
  describe 'binary responses' do
    let(:image_path) { File.join('spec', 'assets', 'pptr.png') }
    let(:fetch_bytes) { "() => fetch('/image.png').then(async (res) => [res.headers.get('content-length'), Array.from(new Uint8Array(await res.arrayBuffer()))])" }

    def expect_mock_image(page)
      page.evaluate(<<~JAVASCRIPT, arg: server_prefix)
        prefix => new Promise((resolve, reject) => {
          const img = document.createElement('img');
          img.onload = () => resolve();
          img.onerror = () => reject(new Error('Could not load the fulfilled PNG'));
          img.src = prefix + '/does-not-exist.png';
          document.body.appendChild(img);
        })
      JAVASCRIPT

      screenshot = ChunkyPNG::Image.from_blob(page.query_selector('img').screenshot)
      snapshot_path = File.join('spec', 'assets', 'request_fulfill', "mock-binary-response-#{browser.browser_type.name}.png")
      snapshot = ChunkyPNG::Image.from_file(snapshot_path)
      expect(screenshot.dimension).to eq(snapshot.dimension)

      # WebKit can round an 8-bit color channel differently across platforms.
      mismatched_pixels = screenshot.pixels.zip(snapshot.pixels).count do |actual, expected|
        actual_channels = ChunkyPNG::Color.to_truecolor_alpha_bytes(actual)
        expected_channels = ChunkyPNG::Color.to_truecolor_alpha_bytes(expected)
        actual_channels.zip(expected_channels).any? { |a, b| (a - b).abs > 1 }
      end
      expect(mismatched_pixels).to eq(0)
    end

    it 'RO-101 should allow mocking binary responses' do
      with_page do |page|
        page.goto(server_empty_page)
        page.route('**/*', -> (route, _) { route.fulfill(contentType: 'image/png', body: File.binread(image_path)) })
        expect_mock_image(page)
      end
    end

    it 'RO-103 should work with file path' do
      with_page do |page|
        page.goto(server_empty_page)
        page.route('**/*', -> (route, _) { route.fulfill(contentType: 'shouldBeIgnored', path: image_path) })
        expect_mock_image(page)
      end
    end

    it 'should send the size in bytes for multibyte text' do
      with_page do |page|
        page.goto(server_empty_page)
        page.route('**/image.png', -> (route, _) { route.fulfill(contentType: 'text/plain; charset=utf-8', body: 'こんにちは') })
        expect(page.evaluate(fetch_bytes)).to eq(['15', 'こんにちは'.bytes])
      end
    end
  end
end
