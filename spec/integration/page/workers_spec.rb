require 'spec_helper'
# https://github.com/microsoft/playwright/blob/main/tests/page/workers.spec.ts

RSpec.describe 'Page#workers' do
  it 'Page.workers', sinatra: true do
    with_page do |page|
      worker = page.expect_worker do
        page.goto("#{server_prefix}/worker/worker.html")
      end
      expect(page.workers.first).to eq(worker)
      expect(worker.url).to include('worker.js')
      expect(worker.evaluate("() => self['workerFunction']()")).to eq('worker function result')

      page.goto(server_empty_page)
      expect(page.workers).to be_empty
    end
  end

  it 'WO-002 should emit created and destroyed events' do
    with_page do |page|
      worker_obj = nil
      worker = page.expect_worker do
        worker_obj = page.evaluate_handle("() => new Worker(URL.createObjectURL(new Blob(['1'], {type: 'application/javascript'})))")
      end
      worker_this = worker.evaluate_handle('() => this')
      worker_destroyed_promise = Concurrent::Promises.resolvable_future
      worker.once('close', ->(w) { worker_destroyed_promise.fulfill(w) })
      page.evaluate('workerObj => workerObj.terminate()', arg: worker_obj)
      expect(worker_destroyed_promise.value!).to eq(worker)
      expect { worker_this.get_property('self') }.to raise_error(/Target page, context or browser has been closed/)
    end
  end

  it 'should report console logs' do
    with_page do |page|
      message = page.expect_event('console') do
        page.evaluate("() => new Worker(URL.createObjectURL(new Blob(['console.log(1)'], {type: 'application/javascript'})))")
      end
      expect(message.text).to eq('1')

      # Firefox's juggler had an issue that reported worker blob urls as frame urls.
      expect(page.url).not_to include('blob')
    end
  end

  it 'should have JSHandles for console logs' do
    with_page do |page|
      log = page.expect_event('console') do
        page.evaluate("() => new Worker(URL.createObjectURL(new Blob(['console.log(1,2,3,this)'], {type: 'application/javascript'})))")
      end
      expect(log.text).to eq('1 2 3 DedicatedWorkerGlobalScope')
      expect(log.args.size).to eq(4)
      expect(log.args.last.get_property('origin').json_value).to eq('null')
    end
  end

  it 'should evaluate' do
    with_page do |page|
      worker = page.expect_worker do
        page.evaluate("() => new Worker(URL.createObjectURL(new Blob(['console.log(1)'], {type: 'application/javascript'})))")
      end
      expect(worker.evaluate('1+1')).to eq(2)
    end
  end

  it 'should report console event on the worker' do
    if respond_to?(:browser_name) && respond_to?(:browser_major_version)
      skip('needs workerScriptLoaded event') if browser_name == 'chromium' && browser_major_version.to_i < 143
    end

    with_page do |page|
      worker = page.expect_worker do
        page.evaluate(<<~JAVASCRIPT)
        () => {
          window.worker = new Worker(URL.createObjectURL(new Blob(['42'], { type: 'application/javascript' })));
        }
        JAVASCRIPT
      end

      message2 = nil
      message3 = nil
      # Register all listeners before emitting the console event, as upstream does.
      message1 = worker.expect_event('console') do
        message2 = page.expect_event('console') do
          message3 = page.context.expect_event('console') do
            worker.evaluate("() => console.log('hello from worker')")
          end
        end
      end

      expect(message1.text).to eq('hello from worker')
      expect(message1.text).to be(message2.text)
      expect(message1.text).to be(message3.text)
    end
  end

  it 'should report console event on the worker when not listening on page or context' do
    with_page do |page|
      worker = page.expect_worker do
        page.evaluate(<<~JAVASCRIPT)
        () => {
          window.worker = new Worker(URL.createObjectURL(new Blob(['42'], { type: 'application/javascript' })));
        }
        JAVASCRIPT
      end

      message = worker.expect_event('console') do
        worker.evaluate("() => console.log('hello from worker')")
      end
      expect(message.text).to eq('hello from worker')
    end
  end

  it 'should report errors' do
    with_page do |page|
      error = page.expect_event('pageerror') do
        page.evaluate(<<~JAVASCRIPT)
        () => new Worker(URL.createObjectURL(new Blob([`
          setTimeout(() => {
            // Do a console.log just to check that we do not confuse it with an error.
            console.log('hey');
            throw new Error('this is my error');
          })
        `], {type: 'application/javascript'})))
        JAVASCRIPT
      end
      expect(error.message).to include('this is my error')
    end
  end

  it 'should clear upon navigation', sinatra: true do
    with_page do |page|
      page.goto(server_empty_page)
      worker = page.expect_worker do
        page.evaluate("() => new Worker(URL.createObjectURL(new Blob(['console.log(1)'], {type: 'application/javascript'})))")
      end
      expect(page.workers.size).to eq(1)
      expect(page.workers.first).to eq(worker)

      worker_closed_promise = Concurrent::Promises.resolvable_future
      worker.once('close', ->(w) { worker_closed_promise.fulfill(w) })
      page.goto("#{server_prefix}/one-style.html")
      expect(page.workers).to be_empty
      Timeout.timeout(1) { worker_closed_promise.value! }
    end
  end

  it 'should clear upon cross-process navigation', sinatra: true do
    with_page do |page|
      page.goto(server_empty_page)
      worker = page.expect_worker do
        page.evaluate("() => new Worker(URL.createObjectURL(new Blob(['console.log(1)'], {type: 'application/javascript'})))")
      end
      expect(page.workers.size).to eq(1)
      expect(page.workers.first).to eq(worker)

      worker_closed_promise = Concurrent::Promises.resolvable_future
      worker.once('close', ->(w) { worker_closed_promise.fulfill(w) })
      page.goto("#{server_cross_process_prefix}/empty.html")
      expect(page.workers).to be_empty
      Timeout.timeout(1) { worker_closed_promise.value! }
    end
  end

  it 'should report network activity', sinatra: true do
    with_page do |page|
      worker = page.expect_worker do
        page.goto("#{server_prefix}/worker/worker.html")
      end
      url = "#{server_prefix}/one-style.css"
      response = page.expect_response(url) do
        request = page.expect_request(url) do
          worker.evaluate("url => fetch(url).then(response => response.text()).then(console.log)", arg: url)
        end
        expect(request.url).to eq(url)
      end
      expect(response.url).to eq(url)
      expect(response.ok).to eq(true)
    end
  end

  it 'should report network activity on worker creation', sinatra: true do
    with_page do |page|
      page.goto(server_empty_page)
      url = "#{server_prefix}/one-style.css"
      response = page.expect_response(url) do
        request = page.expect_request(url) do
          page.evaluate(<<~JAVASCRIPT, arg: url)
          url => new Worker(URL.createObjectURL(new Blob([`
            fetch("${url}").then(response => response.text()).then(console.log);
          `], {type: 'application/javascript'})))
          JAVASCRIPT
        end
        expect(request.url).to eq(url)
      end
      expect(response.url).to eq(url)
      expect(response.ok).to eq(true)
    end
  end
end

# https://github.com/microsoft/playwright/blob/main/tests/page/workers.spec.ts
RSpec.describe 'workers' do
  it 'WO-003 should reject in-flight evaluate and emit close when page closes', sinatra: true do
    with_context do |context|
      page = context.new_page
      page.goto(server_empty_page)
      worker = page.expect_worker do
        page.evaluate("() => new Worker(URL.createObjectURL(new Blob(['1'], { type: 'application/javascript' })))")
      end
      closed = Concurrent::Promises.resolvable_future
      worker.once('close', ->(value) { closed.fulfill(value) })
      evaluation = nil
      worker.expect_event('console') do
        evaluation = Concurrent::Promises.future do
          worker.evaluate("() => { console.log('started'); return new Promise(() => {}); }")
        end
      end
      page.close
      expect { evaluation.value! }.to raise_error(/Target page, context or browser has been closed|Execution context was destroyed/)
      expect(closed.value!).to eq(worker)
    end
  end
end

# https://github.com/microsoft/playwright/blob/main/tests/page/workers.spec.ts
RSpec.describe 'workers' do
  it 'WO-005 should have timestamp on worker console messages' do
    with_page do |page|
      before = (Time.now.to_f * 1000).floor - 10
      message = page.expect_console_message do
        page.evaluate(%q{() => new Worker(URL.createObjectURL(new Blob(['console.log("ts")'], { type: 'application/javascript' })))})
      end
      after = (Time.now.to_f * 1000).floor + 10
      expect(message.text).to eq('ts')
      expect(message.timestamp).to be_between(before, after)
    end
  end
end

# https://github.com/microsoft/playwright/blob/main/tests/page/workers.spec.ts
RSpec.describe 'workers' do
  it 'WO-022 should support offline', sinatra: true do
    skip 'Offline dedicated workers are only supported in Chromium' unless chromium?
    with_page do |page|
      worker = page.expect_worker { page.goto("#{server_prefix}/worker/worker.html") }
      page.context.set_offline(true)
      Timeout.timeout(5) { sleep 0.05 while worker.evaluate('navigator.onLine') }
      expect(worker.evaluate("() => fetch('/one-style.css').catch(() => 'error')")).to eq('error')
      page.context.set_offline(false)
      Timeout.timeout(5) { sleep 0.05 until worker.evaluate('navigator.onLine') }
      expect(worker.evaluate("() => fetch('/one-style.css').then(r => r.status, () => 'error')")).to eq(200)
    end
  end
end

# https://github.com/microsoft/playwright/blob/main/tests/page/workers.spec.ts
RSpec.describe 'workers' do
  it 'WO-032 should run a shared worker after redirected dedicated workers', sinatra: true do
    scripts = {
      'classic' => "importScripts('helper.js'); postMessage(self.value);",
      'module' => "import { value } from './helper.js'; postMessage(value);",
      'shared' => "importScripts('helper.js'); onconnect = event => event.ports[0].postMessage(self.value);",
    }
    scripts.each do |name, script|
      sinatra.get("/#{name}/worker.js") { redirect "/#{name}/v2/worker.js" }
      sinatra.get("/#{name}/v2/helper.js") do
        content_type 'text/javascript'
        name == 'module' ? "export const value = 'v2';" : "self.value = 'v2';"
      end
      sinatra.get("/#{name}/v2/worker.js") do
        content_type 'text/javascript'
        script
      end
    end
    with_page do |page|
      page.goto(server_empty_page)
      scripts.each_key do |name|
        value = page.evaluate(<<~JS, arg: name)
          name => new Promise((resolve, reject) => {
            const url = '/' + name + '/worker.js';
            const worker = name === 'shared' ? new SharedWorker(url) : new Worker(url, { type: name === 'module' ? 'module' : 'classic' });
            worker.onerror = event => reject(new Error(event.message));
            const port = worker instanceof SharedWorker ? worker.port : worker;
            port.onmessage = event => resolve(event.data);
          })
        JS
        expect(value).to eq('v2')
      end
    end
  end
end
