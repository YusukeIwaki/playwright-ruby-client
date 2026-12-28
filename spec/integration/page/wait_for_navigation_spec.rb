require 'spec_helper'

# https://github.com/microsoft/playwright/blob/release-1.65/tests/page/page-wait-for-navigation.spec.ts
RSpec.describe 'Page#expect_navigation', sinatra: true do
  # Run the upstream page and frame navigations with every subset of the Ruby keywords.
  def each_navigation_option
    [{}, { url: '**/grid.html' }].product([{}, { timeout: 5000 }], [{}, { waitUntil: 'load' }]) do |url, timeout, state|
      yield url.merge(timeout).merge(state)
    end
  end

  it 'WA-095 should work' do
    with_page do |page|
      each_navigation_option do |options|
        page.goto(server_empty_page)
        response = page.expect_navigation(**options) do
          page.evaluate('url => window.location.href = url', arg: "#{server_prefix}/grid.html")
        end
        expect(response).to be_ok
        expect(response.url).to include('grid.html')
      end
    end
  end

  it 'WA-096 should respect timeout' do
    with_page do |page|
      expect {
        page.expect_navigation(url: '**/frame.html', timeout: 5000) do
          page.goto(server_empty_page)
        end
      }.to raise_error(Playwright::TimeoutError) { |error|
        expect(error.message).to include('Timeout 5000ms exceeded.')
        expect(error.message).to include(%q(waiting for navigation to "**/frame.html" until 'load'))
        expect(error.message).to include(%(navigated to "#{server_empty_page}"))
      }
    end
  end

  it 'WA-106 should work with url match for same document navigations' do
    with_page do |page|
      page.goto(server_empty_page)
      ready = Concurrent::Promises.resolvable_future
      navigation = Concurrent::Promises.future do
        page.expect_navigation(url: /third\.html/) { ready.fulfill(true) }
      end
      expect(ready.value!(5)).to be(true)
      expect(navigation).not_to be_resolved
      page.evaluate("() => history.pushState({}, '', '/first.html')")
      expect(navigation).not_to be_resolved
      page.evaluate("() => history.pushState({}, '', '/second.html')")
      expect(navigation).not_to be_resolved
      page.evaluate("() => history.pushState({}, '', '/third.html')")
      navigation.value!
      expect(navigation).to be_resolved
    end
  end

  it 'WA-107 should work for cross-process navigations' do
    with_page do |page|
      page.goto(server_empty_page)
      url = "#{server_cross_process_prefix}/empty.html"
      navigation = nil
      response = page.expect_navigation(waitUntil: 'domcontentloaded') do
        navigation = Concurrent::Promises.future { page.goto(url) }
      end
      expect(response.url).to eq(url)
      expect(page.url).to eq(url)
      expect(page.evaluate('document.location.href')).to eq(url)
      navigation.value!
    end
  end

  it 'WA-108 should work on frame' do
    with_page do |page|
      each_navigation_option do |options|
        page.goto("#{server_prefix}/frames/one-frame.html")
        frame = page.frames[1]
        response = frame.expect_navigation(**options) do
          frame.evaluate('url => window.location.href = url', arg: "#{server_prefix}/grid.html")
        end
        expect(response).to be_ok
        expect(response.url).to include('grid.html')
        expect(response.frame).to eq(frame)
        expect(page.url).to include('/frames/one-frame.html')
      end
    end
  end
end
