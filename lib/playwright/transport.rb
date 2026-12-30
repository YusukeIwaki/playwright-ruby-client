# frozen_string_literal: true

require 'json'
require 'rbconfig'
require 'socket'
require "stringio"

module Playwright
  # ref: https://github.com/microsoft/playwright-python/blob/master/playwright/_impl/_transport.py
  class Transport
    # @param playwright_cli_executable_path [String] path to playwright-cli.
    # @param env [Hash{String => String, nil}] additional environment variables for the driver process.
    def initialize(playwright_cli_executable_path:, env: {})
      @driver_executable_path = playwright_cli_executable_path
      @env = env.to_h
      @debug = ENV['DEBUG'].to_s == 'true' || ENV['DEBUG'].to_s == '1'
      @mutex = Mutex.new
    end

    def on_message_received(&block)
      @on_message = block
    end

    def on_driver_closed(&block)
      @on_driver_closed = block
    end

    def on_driver_crashed(&block)
      @on_driver_crashed = block
    end

    class AlreadyDisconnectedError < StandardError ; end

    # @param message [Hash]
    def send_message(message)
      debug_send_message(message) if @debug
      # Protocol arguments can exceed the 100-level default in json 3.
      msg = JSON.generate(message, max_nesting: false)
      # Build the whole frame (4-byte little-endian length header + JSON payload) in a
      # single buffer, and write it at once. Two separate writes can be torn by an
      # asynchronous exception (e.g. Timeout::Error from Timeout.timeout, delivered via
      # Thread#raise), which crashes the driver with a JSON parse error.
      # ref: https://github.com/YusukeIwaki/playwright-ruby-client/issues/392
      frame = [msg.bytesize].pack('V') + msg.b # unsigned 32bit, little endian, real byte size instead of chars
      Thread.handle_interrupt(Object => :never) do
        @mutex.synchronize { @stdin.write(frame) } # write UTF-8 in binary mode as byte stream
      end
    rescue Errno::EPIPE, Errno::ECONNRESET, Errno::ENOTCONN, IOError
      raise AlreadyDisconnectedError.new('send_message failed')
    end

    # Terminate playwright-cli driver.
    #
    # The driver exits when its stdin reaches EOF. A process forked while the driver is
    # running holds a copy of our end of that stdin, so closing ours is not enough.
    # `close_write` shuts the socket down for every copy, so a forked process must not
    # call it: that would stop the driver of the process that started it.
    def stop
      begin
        @stdin.close_write if @pid == Process.pid
      rescue IOError
        # Already closed by an earlier call, or by another thread that is stopping the driver.
      end
      [@stdin, @stdout, @stderr].each { |io| io.close unless io.closed? }
      @thread&.join
    end

    # Start `playwright-cli run-driver`
    #
    # @note This method blocks until playwright-cli exited. Consider using Thread or Future.
    def async_run
      @pid = Process.pid
      @stdin, @stdout, @stderr, @thread = run_driver
      @stdin.binmode  # Ensure Strings are written 1:1 without encoding conversion, necessary for integer values

      Thread.new { handle_stdout }
      Thread.new { handle_stderr }
    end

    private

    # Same as Open3.popen3, except that stdin is a socket where Ruby can fork. See #stop.
    def run_driver
      driver_stdin, stdin = Process.respond_to?(:fork) ? UNIXSocket.pair : IO.pipe
      # As large as a pipe's buffer. macOS defaults to 8 KB, which slows large messages.
      stdin.setsockopt(:SOCKET, :SNDBUF, 65_536) if stdin.is_a?(BasicSocket)
      stdout, driver_stdout = IO.pipe
      stderr, driver_stderr = IO.pipe
      options = { in: driver_stdin, out: driver_stdout, err: driver_stderr }
      options[:pgroup] = true unless RbConfig::CONFIG['host_os'] =~ /mswin|mingw/ # Windows doesn't accept it.
      pid = Process.spawn(@env, "#{@driver_executable_path} run-driver", options)
      [stdin, stdout, stderr, Process.detach(pid)]
    ensure
      [driver_stdin, driver_stdout, driver_stderr].compact.each(&:close)
    end

    def handle_stdout(packet_size: 32_768)
      while chunk = @stdout.read(4)
        length = chunk.unpack1('V') # unsigned 32bit, little endian
        # Driver frames contain UTF-8 JSON regardless of the Ruby process's locale.
        buffer = StringIO.new(''.b)
        (length / packet_size).to_i.times do
          buffer << @stdout.read(packet_size)
        end
        buffer << @stdout.read(length % packet_size)
        obj = JSON.parse(buffer.string)

        debug_recv_message(obj) if @debug
        @on_message&.call(obj)
      end
      # exited the loop on clean EOF. The driver is gone, so reject pending
      # callbacks instead of hanging forever on promises that will never resolve.
      # ref: https://github.com/YusukeIwaki/playwright-ruby-client/issues/392
      @on_driver_closed&.call
    rescue IOError
      # disconnected by remote.
      @on_driver_closed&.call
    end

    def handle_stderr
      while err = @stderr.read
        # IO#read without length on a pipe returns "" (not nil) at EOF.
        # Bail out instead of spinning forever on empty reads.
        break if err.empty?
        # sometimed driver crashes with the error below.
        # --------
        # undefined:1
        # �
        # ^

        # SyntaxError: Unexpected token � in JSON at position 0
        #     at JSON.parse (<anonymous>)
        #     at Transport.transport.onmessage (/home/runner/work/playwright-ruby-client/playwright-ruby-client/node_modules/playwright/lib/cli/driver.js:42:73)
        #     at Immediate.<anonymous> (/home/runner/work/playwright-ruby-client/playwright-ruby-client/node_modules/playwright/lib/protocol/transport.js:74:26)
        #     at processImmediate (internal/timers.js:461:21)
        #
        # Node >= 16 prints '<anonymous_script>:1' instead of 'undefined:1'.
        # ref: https://github.com/YusukeIwaki/playwright-ruby-client/issues/392
        if err.include?('undefined:1') || err.include?('<anonymous_script>:1') ||
            err.include?('is not valid JSON')
          @on_driver_crashed&.call
          break
        end
        $stderr.write(err)
      end
    rescue IOError
      # disconnected by remote.
      @on_driver_closed&.call
    end

    def debug_send_message(message)
      metadata = message.delete(:metadata)
      puts "\x1b[33mSEND>\x1b[0m#{shorten_double_quoted_string(message)}"
      message[:metadata] = metadata
    end

    def debug_recv_message(message)
      puts "\x1b[33mRECV>\x1b[0m#{shorten_double_quoted_string(message)}"
    end

    def shorten_double_quoted_string(message, maxlen: 512)
      message.to_s.gsub(/"([^"]+)"/) do |str|
        if $1.length > maxlen
          "\"#{$1[0...maxlen]}...\""
        else
          str
        end
      end
    end
  end
end
