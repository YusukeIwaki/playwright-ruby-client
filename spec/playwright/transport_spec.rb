require 'spec_helper'

# Regression tests for https://github.com/YusukeIwaki/playwright-ruby-client/issues/392
#
# 1. Transport#send_message must write each protocol frame atomically, so that an
#    asynchronous exception (Timeout.timeout delivers Timeout::Error via Thread#raise)
#    can never tear a frame and crash the driver.
# 2. A crashed/dead driver must be detected (Node >= 16 crash banner, clean EOF on
#    stdout) instead of hanging forever on promises that will never resolve.
RSpec.describe Playwright::Transport do
  let(:transport) { Playwright::Transport.new(playwright_cli_executable_path: 'dummy') }

  class RecordingStdin
    attr_reader :writes

    def initialize
      @writes = []
    end

    def write(chunk)
      @writes << chunk.dup
      chunk.bytesize
    end
  end

  # Fake stdin that lets a raiser thread deliver an asynchronous exception
  # deterministically while #write is in flight: it notifies via `entered`,
  # then blocks on `release` until the raiser has called Thread#raise.
  class RacyStdin < RecordingStdin
    def initialize(entered:, release:)
      super()
      @entered = entered
      @release = release
    end

    def write(chunk)
      @writes << chunk.dup
      @entered.push(:entered)
      @release.pop
      chunk.bytesize
    end
  end

  # Parses length-prefixed frames. Returns [frames, trailing_bytes].
  def parse_frames(bytes)
    frames = []
    rest = bytes.dup.force_encoding(Encoding::BINARY)
    until rest.empty?
      break if rest.bytesize < 4
      length = rest[0, 4].unpack1('V')
      payload = rest[4, length]
      break if payload.nil? || payload.bytesize != length
      frames << JSON.parse(payload)
      rest = (rest[(4 + length)..-1] || '').b
    end
    [frames, rest]
  end

  describe '#send_message' do
    it 'writes a single length-prefixed JSON frame' do
      stdin = RecordingStdin.new
      transport.instance_variable_set(:@stdin, stdin)
      message = { id: 1, guid: 'guid', method: 'method', params: { foo: 'bar', multibyte: 'あいう' }, metadata: {} }

      transport.send_message(message)

      expect(stdin.writes.count).to eq(1)
      frames, rest = parse_frames(stdin.writes.join.b)
      expect(rest).to eq(''.b)
      expect(frames).to eq([JSON.parse(JSON.dump(message))])
    end

    it 'sends a 32 KB message without waiting for the driver to read it' do
      transport = Playwright::Transport.new(playwright_cli_executable_path: "#{RbConfig.ruby} -e 'sleep 1'")
      transport.async_run

      # If this had to wait, it would fail when the driver exits.
      expect { transport.send_message('x' * 32_768) }.not_to raise_error
    ensure
      transport.stop
    end

    it 'reports a driver that resets the connection as disconnected' do
      stdin = RecordingStdin.new
      allow(stdin).to receive(:write).and_raise(Errno::ECONNRESET)
      transport.instance_variable_set(:@stdin, stdin)

      expect { transport.send_message({ id: 1 }) }.to raise_error(Playwright::Transport::AlreadyDisconnectedError)
    end

    # macOS can report this when the driver exits during a write.
    it 'reports a driver whose socket is no longer connected as disconnected' do
      stdin = Socket.new(:UNIX, :STREAM)
      transport.instance_variable_set(:@stdin, stdin)

      expect { transport.send_message({ id: 1 }) }.to raise_error(Playwright::Transport::AlreadyDisconnectedError)
    ensure
      stdin.close
    end

    it 'writes the frame atomically even when an asynchronous Timeout::Error arrives mid-write' do
      entered = Queue.new
      release = Queue.new
      stdin = RacyStdin.new(entered: entered, release: release)
      transport.instance_variable_set(:@stdin, stdin)
      message = { id: 7, guid: 'guid', method: 'evaluate', params: { expression: '1 + 1' }, metadata: {} }

      main = Thread.current
      raiser = Thread.new do
        entered.pop
        main.raise(Timeout::Error, 'simulated Timeout.timeout')
        release.push(:go)
      end

      begin
        expect {
          Timeout.timeout(10) { transport.send_message(message) }
        }.to raise_error(Timeout::Error, 'simulated Timeout.timeout')
        raiser.join(10)
        expect(raiser.alive?).to eq(false)
      ensure
        raiser.kill
        raiser.join
      end

      # The deferred error must still reach the caller, but only after the
      # complete frame is on the wire. A torn frame crashes the driver.
      frames, rest = parse_frames(stdin.writes.join.b)
      expect(rest).to eq(''.b)
      expect(frames).to eq([JSON.parse(JSON.dump(message))])
    end
  end

  describe '#stop' do
    def transport_running(command)
      transport = Playwright::Transport.new(playwright_cli_executable_path: command)
      transport.async_run
      transport
    end

    # Runs Ruby code in place of the driver. "run-driver" is passed as an argument.
    def ruby_driver(code)
      "#{RbConfig.ruby} -e '#{code}'"
    end

    def driver_process(transport)
      transport.instance_variable_get(:@thread)
    end

    # The forked process inherits a copy of the driver's stdin.
    def with_running_forked_process
      pid = fork { sleep }
      yield
    ensure
      Process.kill(:KILL, pid)
      Process.wait(pid)
    end

    it 'lets the driver exit by itself' do
      transport = transport_running(ruby_driver('$stdin.read'))

      transport.stop

      expect(driver_process(transport).value).to be_success
    end

    it 'waits for a driver that needs time to shut down' do
      transport = transport_running(ruby_driver('$stdin.read; sleep 2'))

      transport.stop

      expect(driver_process(transport).value).to be_success
    end

    it 'waits for the driver when another thread already closed its stdin' do
      transport = transport_running(ruby_driver('$stdin.read; sleep 1'))
      transport.instance_variable_get(:@stdin).close

      transport.stop

      expect(driver_process(transport)).not_to be_alive
    end

    it 'lets the driver exit by itself while a forked process still holds its stdin' do
      transport = transport_running(ruby_driver('$stdin.read'))

      with_running_forked_process do
        Timeout.timeout(10) { transport.stop }
      end

      expect(driver_process(transport).value).to be_success
    end

    it 'waits for a driver started through a shell while a forked process still holds its stdin' do
      Dir.mktmpdir do |dir|
        finished = File.join(dir, 'finished')
        driver = ruby_driver('trap(:TERM, :IGNORE); $stdin.read; sleep 2; File.write(ARGV.first, "")')
        transport = transport_running("true && #{driver} #{finished}")

        with_running_forked_process do
          Timeout.timeout(10) { transport.stop }
        end

        expect(File).to exist(finished)
      end
    end

    it 'keeps the driver running when a forked process stops its own copy' do
      transport = transport_running(ruby_driver('$stdin.read'))

      pid = fork do
        transport.stop
        exit!(0)
      end
      Process.wait(pid)

      expect(driver_process(transport).join(1)).to be_nil
    ensure
      transport.stop
    end
  end

  describe 'driver crash detection' do
    # Node >= 16 prints <anonymous_script>:1 instead of undefined:1.
    NODE16_CRASH = <<~CRASH
      <anonymous_script>:1
      p
      ^

      SyntaxError: Unexpected token 'p', "p..." is not valid JSON
          at JSON.parse (<anonymous>)
          at transport.onmessage (/path/to/playwright-core/lib/coreBundle.js:69939:73)
      Node.js v22.22.0
    CRASH

    NODE14_CRASH = <<~CRASH
      undefined:1
      \uFFFD
      ^

      SyntaxError: Unexpected token \uFFFD in JSON at position 0
          at JSON.parse (<anonymous>)
          at Transport.transport.onmessage (/path/to/playwright/lib/cli/driver.js:42:73)
    CRASH

    def with_stderr(content)
      reader, writer = IO.pipe
      writer.write(content)
      writer.close
      transport.instance_variable_set(:@stderr, reader)
      yield
    ensure
      reader.close unless reader.closed?
    end

    def silence_stderr
      orig = $stderr
      $stderr = StringIO.new
      yield
    ensure
      $stderr = orig
    end

    it 'detects a driver crash from the Node >= 16 error banner' do
      crashed = false
      transport.on_driver_crashed { crashed = true }
      with_stderr(NODE16_CRASH) { silence_stderr { transport.send(:handle_stderr) } }
      expect(crashed).to eq(true)
    end

    it 'detects a driver crash from the Node <= 14 error banner' do
      crashed = false
      transport.on_driver_crashed { crashed = true }
      with_stderr(NODE14_CRASH) { silence_stderr { transport.send(:handle_stderr) } }
      expect(crashed).to eq(true)
    end

    it 'does not report a crash for ordinary stderr output' do
      crashed = false
      transport.on_driver_crashed { crashed = true }
      with_stderr("some log line\n") { silence_stderr { transport.send(:handle_stderr) } }
      expect(crashed).to eq(false)
    end
  end

  describe 'driver stdout handling' do
    it 'notifies driver closed on clean EOF instead of hanging' do
      reader, writer = IO.pipe
      writer.close
      transport.instance_variable_set(:@stdout, reader)
      closed = false
      transport.on_driver_closed { closed = true }
      begin
        transport.send(:handle_stdout)
      ensure
        reader.close unless reader.closed?
      end
      expect(closed).to eq(true)
    end

    it 'dispatches UTF-8 messages even when the locale is ASCII' do
      reader, writer = IO.pipe
      message = { 'id' => 1, 'result' => { 'entries' => [{ 'value' => '/日本/test.har' }] } }
      payload = JSON.dump(message).b
      writer.write([payload.bytesize].pack('V') + payload)
      writer.close
      transport.instance_variable_set(:@stdout, reader)
      received = []
      transport.on_message_received { |msg| received << msg }
      original_encoding = Encoding.default_external
      begin
        Encoding.default_external = Encoding::US_ASCII
        transport.send(:handle_stdout)
      ensure
        Encoding.default_external = original_encoding
        reader.close unless reader.closed?
      end
      expect(received).to eq([message])
    end
  end

  describe 'driver environment' do
    # Stands in for the driver: prints the variable instead of speaking the protocol.
    let(:print_env_command) { %("#{RbConfig.ruby}" -e "print ENV.fetch('PW_TRANSPORT_SPEC', 'unset')") }

    def driver_output(transport)
      stdin, stdout, stderr, thread = transport.send(:run_driver)
      stdin.close
      output = stdout.read
      thread.join
      output
    ensure
      [stdin, stdout, stderr].each { |io| io.close if io && !io.closed? }
    end

    around do |example|
      original = ENV['PW_TRANSPORT_SPEC']
      begin
        example.run
      ensure
        ENV['PW_TRANSPORT_SPEC'] = original
      end
    end

    it 'passes env to the driver without changing ENV' do
      ENV.delete('PW_TRANSPORT_SPEC')
      transport = Playwright::Transport.new(playwright_cli_executable_path: print_env_command, env: { 'PW_TRANSPORT_SPEC' => 'driver' })

      expect(driver_output(transport)).to eq('driver')
      expect(ENV['PW_TRANSPORT_SPEC']).to be_nil
    end

    it 'inherits ENV when env is not given' do
      ENV['PW_TRANSPORT_SPEC'] = 'inherited'
      transport = Playwright::Transport.new(playwright_cli_executable_path: print_env_command)

      expect(driver_output(transport)).to eq('inherited')
    end

    it 'inherits ENV when env is nil' do
      ENV['PW_TRANSPORT_SPEC'] = 'inherited'
      transport = Playwright::Transport.new(playwright_cli_executable_path: print_env_command, env: nil)

      expect(driver_output(transport)).to eq('inherited')
    end

    it 'unsets inherited variables set to nil in env' do
      ENV['PW_TRANSPORT_SPEC'] = 'inherited'
      transport = Playwright::Transport.new(playwright_cli_executable_path: print_env_command, env: { 'PW_TRANSPORT_SPEC' => nil })

      expect(driver_output(transport)).to eq('unset')
    end

    it 'starts the driver on Windows, which has neither fork nor pgroup' do
      ENV.delete('PW_TRANSPORT_SPEC')
      transport = Playwright::Transport.new(playwright_cli_executable_path: print_env_command, env: { 'PW_TRANSPORT_SPEC' => 'driver' })
      allow(Process).to receive(:respond_to?).and_call_original
      allow(Process).to receive(:respond_to?).with(:fork).and_return(false)
      stub_const('RbConfig::CONFIG', RbConfig::CONFIG.merge('host_os' => 'mingw32'))
      hide_const('UNIXSocket') # Ruby on Windows doesn't always define it.
      expect(Process).to receive(:spawn).with(anything, anything, hash_excluding(:pgroup)).and_call_original

      expect(driver_output(transport)).to eq('driver')
    end

    it 'starts the driver when RubyGems is disabled' do
      script = <<~RUBY
        require ARGV.first
        transport = Playwright::Transport.new(playwright_cli_executable_path: 'cat #')
        transport.async_run
        transport.stop
      RUBY
      transport_path = File.expand_path('../../lib/playwright/transport', __dir__)

      # Bundler's RUBYOPT would load RubyGems again.
      started = system({ 'RUBYOPT' => nil }, RbConfig.ruby, '--disable-gems', '-e', script, transport_path)
      expect(started).to eq(true)
    end
  end
end
