require 'spec_helper'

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

  it 'should fulfill json' do
    with_page do |page|
      page.route('**/*', -> (route, _) {
        route.fulfill(
          status: 201,
          headers: { foo: 'bar' },
          json: { bar: 'baz' },
        )
      })

      response = page.goto(server_empty_page)
      expect(response.status).to eq(201)
      expect(response.headers['content-type']).to eq('application/json')
      expect(page.evaluate('() => document.body.textContent')).to eq(JSON.generate({ bar: 'baz' }))
    end
  end

  describe 'binary responses' do
    let(:image_path) { File.join('spec', 'assets', 'pptr.png') }
    let(:image) { File.binread(image_path) }
    let(:fetch_bytes) { "() => fetch('/image.png').then(async (res) => [res.headers.get('content-length'), Array.from(new Uint8Array(await res.arrayBuffer()))])" }

    it 'should allow mocking binary responses' do
      with_page do |page|
        page.goto(server_empty_page)
        page.route('**/image.png', -> (route, _) { route.fulfill(contentType: 'image/png', body: image) })
        expect(page.evaluate(fetch_bytes)).to eq([image.bytesize.to_s, image.bytes])
      end
    end

    it 'should allow mocking binary responses with a path' do
      with_page do |page|
        page.goto(server_empty_page)
        page.route('**/image.png', -> (route, _) { route.fulfill(path: image_path) })
        expect(page.evaluate(fetch_bytes)).to eq([image.bytesize.to_s, image.bytes])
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
