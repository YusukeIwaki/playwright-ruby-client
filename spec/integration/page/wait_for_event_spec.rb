require 'spec_helper'

# Apply the upstream waitForEvent timeout cases to each Ruby event helper.
# https://github.com/microsoft/playwright/blob/release-1.65/tests/page/page-filechooser.spec.ts#L188-L199
# https://github.com/microsoft/playwright/blob/release-1.65/tests/page/page-wait-for-request.spec.ts#L47-L62
RSpec.describe 'Event timeouts' do
  def check_timeouts(page, event, &wait)
    # FC-011 should respect timeout
    expect { wait.call(timeout: 1) }.to raise_error(Playwright::TimeoutError)

    # WA-123 should respect timeout
    expect {
      wait.call(predicate: ->(_) { false }, timeout: 1)
    }.to raise_error(Playwright::TimeoutError, /Timeout 1ms exceeded while waiting for event "#{event}"/)

    page.context.default_timeout = 1
    # FC-012 should respect default timeout when there is no custom timeout
    expect { wait.call }.to raise_error(Playwright::TimeoutError)

    # WA-124 should respect default timeout
    expect {
      wait.call(predicate: ->(_) { false })
    }.to raise_error(Playwright::TimeoutError)
  end

  {
    expect_console_message: 'console',
    expect_download: 'download',
    expect_file_chooser: 'filechooser',
    expect_popup: 'popup',
    expect_request_finished: 'requestfinished',
    expect_websocket: 'websocket',
    expect_worker: 'worker',
  }.each do |method, event|
    it "Page##{method}" do
      with_page { |page| check_timeouts(page, event, &page.method(method)) }
    end
  end

  it 'Page#expect_event' do
    with_page do |page|
      check_timeouts(page, 'request') { |**options| page.expect_event('request', **options) }
    end
  end

  it 'BrowserContext#expect_console_message' do
    with_page { |page| check_timeouts(page, 'console', &page.context.method(:expect_console_message)) }
  end

  it 'BrowserContext#expect_page' do
    with_page { |page| check_timeouts(page, 'page', &page.context.method(:expect_page)) }
  end

  it 'BrowserContext#expect_event' do
    with_page do |page|
      check_timeouts(page, 'response') { |**options| page.context.expect_event('response', **options) }
    end
  end

  it 'Worker#expect_event', sinatra: true do
    with_page do |page|
      worker = page.expect_worker { page.goto("#{server_prefix}/worker/worker.html") }
      check_timeouts(page, 'close') { |**options| worker.expect_event('close', **options) }
    end
  end

  it 'WebSocket#expect_event', sinatra: true, web_socket: true do
    with_page do |page|
      socket = page.expect_websocket { page.evaluate("window.ws = new WebSocket('#{ws_url}')") }
      check_timeouts(page, 'framesent') { |**options| socket.expect_event('framesent', **options) }
    end
  end
end
