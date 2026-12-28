require 'spec_helper'
# https://github.com/microsoft/playwright/blob/main/tests/library/screencast.spec.ts
require_relative 'video_player_helper'

# https://github.com/microsoft/playwright/blob/release-1.60/tests/library/screencast.spec.ts
RSpec.describe 'screencast', sinatra: true do
  include IntegrationVideoHelpers

  before { skip 'screencast is not available in remote mode' if remote? }

  it 'SC-039 start should record mp4 video in Chromium' do
    Dir.mktmpdir do |dir|
      path = File.join(dir, 'video.mp4')
      with_page(viewport: { width: 1000, height: 400 }) do |page|
        unless chromium?
          expect { page.screencast.start(path: path) }.to raise_error(/Recording mp4 video is not supported/)
          page.screencast.start(path: File.join(dir, 'video.webm'))
          page.screencast.stop
          next
        end

        frames = []
        page.screencast.start(path: path, size: { width: 500, height: 400 }) { |frame| frames << frame[:data] }
        page.evaluate("() => document.body.style.backgroundColor = 'red'")
        ensure_some_frames(page)
        page.screencast.stop
        expect(frames).not_to be_empty
        data = File.binread(path)
        expect(data).to include('av01')
        video = page.evaluate(<<~JS, arg: Base64.strict_encode64(data))
          async base64 => {
            const video = document.createElement('video');
            video.src = 'data:video/mp4;base64,' + base64;
            await new Promise((resolve, reject) => {
              video.onloadedmetadata = resolve;
              video.onerror = () => reject(new Error('Failed to load the video'));
            });
            return { width: video.videoWidth, height: video.videoHeight, duration: video.duration };
          }
        JS
        expect(video).to include('width' => 500, 'height' => 200)
        expect(video['duration']).to be > 0
        second = File.join(dir, 'video2.mp4')
        page.screencast.start(path: second)
        ensure_some_frames(page)
        page.screencast.stop
        expect(File.binread(second)).to include('av01')
      end
      next unless chromium?

      artifacts = File.join(dir, 'artifacts')
      browser_type.launch(artifactsDir: artifacts) do |other|
        context = other.new_context
        first = context.new_page
        second = context.new_page
        first.screencast.start(path: File.join(dir, 'video3.mp4'))
        first.close
        expect(Dir[File.join(artifacts, '**/*.mp4')].size).to eq(1)
        second.screencast.start(path: File.join(dir, 'video4.mp4'))
        context.close
        expect(Dir[File.join(artifacts, '**/*.mp4')].size).to eq(2)
      end
    end
  end

  it 'SC-040 start should record a page opened in the background' do
    skip 'Firefox records the selected tab' if firefox?

    size = { width: 800, height: 800 }
    Dir.mktmpdir do |dir|
      with_context(viewport: size) do |context|
        context.new_page
        page = context.new_page(background: true)
        path = File.join(dir, 'background-video.webm')
        page.screencast.start(path: path, size: size)
        page.evaluate("() => document.body.style.backgroundColor = 'red'")
        ensure_some_frames(page)
        page.screencast.stop
        # macOS WebKit scales background content to 90% and pads the frame gray.
        content_width = webkit? && RUBY_PLATFORM.include?('darwin') ? 720 : size[:width]
        expect_red_frames(path, size, content_width: content_width)
      end
    end
  end

  it 'SC-001 screencast.start delivers frames via onFrame callback' do
    context = browser.new_context(viewport: { width: 1000, height: 400 })
    page = context.new_page

    frames = []
    size = { width: 500, height: 400 }
    page.screencast.start(size: size) { |frame| frames << frame[:data] }
    page.goto(server_empty_page)
    page.evaluate("() => document.body.style.backgroundColor = 'red'")
    ensure_some_frames(page)
    page.screencast.stop

    expect(frames.length).to be > 0
    frames.each do |frame|
      expect(frame.bytes[0]).to eq(0xff)
      expect(frame.bytes[1]).to eq(0xd8)
    end
    dimensions = jpeg_dimensions(frames.last)
    expect(dimensions[:width]).to eq(500)
    expect(dimensions[:height]).to eq(200)

    context.close
  end

  # https://github.com/microsoft/playwright/blob/v1.62.1/tests/library/screencast.spec.ts
  it 'applies backpressure while async onFrame callback is pending' do
    context = browser.new_context(viewport: { width: 500, height: 400 })
    page = context.new_page
    release_callback = Concurrent::Promises.resolvable_future
    first_frame_received = Concurrent::Promises.resolvable_future
    mutex = Mutex.new
    frame_count = 0
    last_frame_timestamp = nil

    begin
      page.screencast.start do
        first = false
        mutex.synchronize do
          frame_count += 1
          last_frame_timestamp = Time.now
          first = frame_count == 1
        end
        first_frame_received.fulfill(nil) if first
        release_callback.value!
      end

      page.goto(server_empty_page)
      page.evaluate(<<~JAVASCRIPT)
        () => {
          const animate = () => {
            document.body.style.backgroundColor = document.body.style.backgroundColor === 'red' ? 'blue' : 'red';
            requestAnimationFrame(animate);
          };
          requestAnimationFrame(animate);
        }
      JAVASCRIPT

      first_frame_received.value!
      Timeout.timeout(30) do
        sleep 0.05 until mutex.synchronize { Time.now - last_frame_timestamp > 1 }
      end
      frames_while_blocked, last_timestamp = mutex.synchronize { [frame_count, last_frame_timestamp] }
      expect(Time.now - last_timestamp).to be > 1
      ensure_some_frames(page)
      expect(mutex.synchronize { frame_count }).to eq(frames_while_blocked)

      release_callback.fulfill(nil)
      Timeout.timeout(30) do
        loop do
          page.evaluate("() => document.body.style.backgroundColor = document.body.style.backgroundColor === 'red' ? 'blue' : 'red'")
          ensure_some_frames(page)
          break if mutex.synchronize { frame_count } > frames_while_blocked
        end
      end
    ensure
      release_callback.fulfill(nil) unless release_callback.resolved?
      page.screencast.stop
      context.close
    end
  end

  it 'onFrame receives viewport size' do
    context = browser.new_context(viewport: { width: 1000, height: 400 })
    page = context.new_page

    frames = []
    page.screencast.start(size: { width: 500, height: 400 }) do |frame|
      frames << {
        timestamp: frame[:timestamp],
        viewportWidth: frame[:viewportWidth],
        viewportHeight: frame[:viewportHeight],
      }
    end
    page.goto(server_empty_page)
    ensure_some_frames(page)
    page.screencast.stop

    expect(frames.length).to be > 0
    frames.each do |frame|
      expect(frame[:viewportWidth]).to eq(1000)
      expect(frame[:viewportHeight]).to eq(400)
      expect(frame[:timestamp]).to be_a(Numeric)
    end

    context.close
  end

  it 'start throws if screencast is already started' do
    context = browser.new_context(viewport: { width: 500, height: 400 })
    page = context.new_page

    page.screencast.start {}
    expect { page.screencast.start {} }.to raise_error(/Screencast is already started/)

    page.screencast.stop
    context.close
  end

  it 'start allows restart with different options after stop' do
    context = browser.new_context(viewport: { width: 500, height: 400 })
    page = context.new_page

    page.screencast.start(size: { width: 500, height: 400 }) {}
    page.screencast.stop
    page.screencast.start(size: { width: 320, height: 240 }) {}
    page.screencast.stop
    context.close
  end

  it 'start returns a disposable that stops screencast' do
    context = browser.new_context(viewport: { width: 500, height: 400 })
    page = context.new_page

    frames = []
    page.screencast.start(size: { width: 500, height: 400 }) { |frame| frames << frame[:data] }
    page.goto(server_empty_page)
    page.evaluate("() => document.body.style.backgroundColor = 'red'")
    ensure_some_frames(page)
    page.screencast.stop

    frame_count_after_dispose = frames.length
    expect(frame_count_after_dispose).to be > 0

    page.evaluate("() => document.body.style.backgroundColor = 'blue'")
    ensure_some_frames(page)
    expect(frames.length).to eq(frame_count_after_dispose)

    context.close
  end

  it 'start/stop twice without path creates two files in artifactsDir' do
    Dir.mktmpdir do |dir|
      artifacts_dir = File.join(dir, 'artifacts')
      browser_type.launch(artifactsDir: artifacts_dir) do |launched_browser|
        size = { width: 800, height: 800 }
        context = launched_browser.new_context(viewport: size)
        page = context.new_page

        page.screencast.start(path: File.join(dir, 'video1.webm'), size: size)
        page.evaluate("() => document.body.style.backgroundColor = 'red'")
        ensure_some_frames(page)
        page.screencast.stop

        page.screencast.start(path: File.join(dir, 'video2.webm'), size: size)
        page.evaluate("() => document.body.style.backgroundColor = 'blue'")
        ensure_some_frames(page)
        page.screencast.stop

        video_files = Dir[File.join(artifacts_dir, '*.webm')]
        expect(video_files.length).to eq(2)

        context.close
      end
    end
  end

  it 'start should work when recordVideo is set' do
    Dir.mktmpdir do |dir|
      auto_dir = File.join(dir, 'auto')
      manual_dir = File.join(dir, 'manual')
      context = browser.new_context(record_video_dir: auto_dir)
      page = context.new_page

      page.screencast.start(path: File.join(manual_dir, 'video.webm'))
      page.evaluate("() => document.body.style.backgroundColor = 'blue'")
      ensure_some_frames(page)
      page.screencast.stop
      video_files1 = Dir[File.join(manual_dir, '*.webm')]
      expect(video_files1.length).to eq(1)

      context.close
      video_files2 = Dir[File.join(auto_dir, '*.webm')]
      expect(video_files2.length).to eq(1)
    end
  end

  it 'start should fail when another recording is in progress' do
    Dir.mktmpdir do |dir|
      with_page do |page|
        page.screencast.start(path: File.join(dir, 'video.webm'))
        expect {
          page.screencast.start(path: File.join(dir, 'video2.webm'))
        }.to raise_error(/Screencast is already started/)
      end
    end
  end

  it 'stop should not fail when no recording is in progress' do
    context = browser.new_context
    page = context.new_page
    page.screencast.stop
    context.close
  end

  it 'start should finish when page is closed' do
    Dir.mktmpdir do |dir|
      context = browser.new_context
      page = context.new_page
      video_path = File.join(dir, 'video.webm')
      page.screencast.start(path: video_path, size: { width: 800, height: 800 })
      page.evaluate("() => document.body.style.backgroundColor = 'red'")
      ensure_some_frames(page)
      page.close
      expect { page.screencast.stop }.to raise_error(/closed/)
      context.close
    end
  end

  it 'empty video' do
    Dir.mktmpdir do |dir|
      size = { width: 800, height: 800 }
      context = browser.new_context(viewport: size)
      page = context.new_page
      video_path = File.join(dir, 'empty-video.webm')
      page.screencast.start(path: video_path, size: size)
      page.screencast.stop
      context.close
      expect_frames(video_path, size, :almost_white?) { |color| almost_white?(color) }
    end
  end

  it 'start dispose stops recording' do
    Dir.mktmpdir do |dir|
      size = { width: 800, height: 800 }
      context = browser.new_context(viewport: size)
      page = context.new_page
      video_path = File.join(dir, 'dispose-video.webm')
      disposable = page.screencast.start(path: video_path, size: size)
      page.evaluate("() => document.body.style.backgroundColor = 'red'")
      ensure_some_frames(page)
      disposable.dispose
      expect_red_frames(video_path, size)
      context.close
    end
  end

  # https://github.com/microsoft/playwright/blob/release-1.64/tests/library/screencast.spec.ts
  it 'start should record video with the requested fps' do
    Dir.mktmpdir do |dir|
      with_page do |page|
        path = File.join(dir, 'video.webm')
        page.screencast.start(path: path, fps: 60)
        ensure_some_frames(page)
        page.screencast.stop
        expect(IntegrationVideoPlayer.new(path).fps).to eq(60)
      end
    end
  end

  it 'start should throw on invalid fps' do
    Dir.mktmpdir do |dir|
      with_page do |page|
        expect { page.screencast.start(path: File.join(dir, 'video.webm'), fps: -1) }.to raise_error(/"fps" must be a positive number, got -1/)
      end
    end
  end

end
