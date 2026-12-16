require 'spec_helper'
require 'playwright/web_socket_client'

# https://github.com/microsoft/playwright/blob/v1.65.1/tests/library/browsertype-connect.spec.ts
RSpec.describe 'Playwright.connect_to_browser_server handshake' do
  def with_server(**options, &on_request)
    TCPServer.open('127.0.0.1', 0) do |server|
      endpoint = "ws://127.0.0.1:#{server.addr[1]}/"
      worker = Thread.new do
        socket = server.accept
        socket.gets("\r\n\r\n")
        on_request.call(socket)
      ensure
        socket&.close
      end
      begin
        Timeout.timeout(5) { Playwright.connect_to_browser_server(endpoint, **options) }
      ensure
        unless worker.join(1)
          worker.kill
          raise 'Client did not disconnect'
        end
      end
    end
  end

  it 'reports a server disconnect during the handshake' do
    expect { with_server { |socket| socket.close } }.to raise_error(
      Playwright::WebSocketClient::TransportError, /closed during WebSocket handshake/
    )
  end

  it 'should print HTTP error' do
    expect { with_server { |socket| socket.write("HTTP/1.1 401 Unauthorized\r\n\r\n") } }.to raise_error(
      Playwright::WebSocketClient::TransportError, /401/
    )
  end

  it 'should timeout in socket while connecting' do
    expect { with_server(handshake_timeout: 100) { |socket| socket.read } }.to raise_error(Playwright::TimeoutError, /100ms/)
  end
end
