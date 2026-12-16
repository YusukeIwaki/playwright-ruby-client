require 'spec_helper'

RSpec.describe 'Playwright.connect_to_browser_server' do
  around do |example|
    unless ENV['PLAYWRIGHT_BROWSER_WS_ENDPOINT']
      skip 'This spec requires PLAYWRIGHT_BROWSER_WS_ENDPOINT'
    end

    Playwright.connect_to_browser_server(ENV['PLAYWRIGHT_BROWSER_WS_ENDPOINT']) do |browser|
      @browser = browser
      example.run
    end
  end

  def with_page(**kwargs, &block)
    page = @browser.new_page(**kwargs)
    begin
      block.call(page)
    ensure
      page.close unless page.closed?
    end
  end

  it 'should work' do
    with_page do |page|
      page.goto('https://github.com/YusukeIwaki')
    end
  end
end

# https://github.com/microsoft/playwright/blob/v1.65.1/tests/library/browsertype-connect.spec.ts#L288
RSpec.describe 'Playwright.connect_to_browser_server headers' do
  it 'should send default User-Agent and X-Playwright-Browser headers with connect request' do
    require 'playwright/web_socket_client'

    TCPServer.open('127.0.0.1', 0) do |server|
      request = Thread.new do
        socket = server.accept
        headers = socket.gets("\r\n\r\n")
        socket.write("HTTP/1.1 428 Precondition Required\r\n\r\n")
        headers
      ensure
        socket&.close
      end

      version = Playwright::COMPATIBLE_PLAYWRIGHT_VERSION
      expect do
        Timeout.timeout(5) do
          Playwright.connect_to_browser_server("ws://127.0.0.1:#{server.addr[1]}/", browser_type: 'firefox')
        end
      end.to raise_error(Playwright::WebSocketClient::TransportError, /428.*Playwright #{Regexp.escape(version)}/)

      expect(request.value).to match(/^User-Agent: Playwright\/#{Regexp.escape(version)}\r$/i)
      expect(request.value).to match(/^X-Playwright-Browser: firefox\r$/i)
    end
  end
end
