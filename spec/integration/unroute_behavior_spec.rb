require 'spec_helper'

# https://github.com/microsoft/playwright/blob/v1.65.1/tests/library/unroute-behavior.spec.ts
RSpec.describe 'unrouteAll', sinatra: true do
  %w[page context].each do |scope|
    it "#{scope}.unrouteAll should wait for pending handlers to complete" do
      with_page do |page|
        target = scope == 'page' ? page : page.context
        second_handler_called = false
        target.route(/.*/, -> (route, _) {
          second_handler_called = true
          route.abort
        })
        started = Concurrent::Promises.resolvable_future
        barrier = Concurrent::Promises.resolvable_future
        target.route(/.*/, -> (route, _) {
          started.fulfill(nil)
          barrier.value!
          route.fallback
        })

        navigation = Concurrent::Promises.future { page.goto(server_empty_page) }
        started.value!
        unroute = Concurrent::Promises.future { target.unroute_all(behavior: 'wait') }
        begin
          expect(unroute.wait(0.5)).to be(false)
        ensure
          barrier.fulfill(nil)
        end
        unroute.value!
        navigation.value!
        expect(second_handler_called).to be(false)
      end
    end

    it "#{scope}.unrouteAll should not wait for pending handlers to complete if behavior is ignoreErrors" do
      with_page do |page|
        target = scope == 'page' ? page : page.context
        second_handler_called = false
        target.route(/.*/, -> (route, _) {
          second_handler_called = true
          route.abort
        })
        started = Concurrent::Promises.resolvable_future
        barrier = Concurrent::Promises.resolvable_future
        raised = Concurrent::Promises.resolvable_future
        target.route(/.*/, -> (_, _) {
          started.fulfill(nil)
          barrier.value!
          begin
            raise 'Handler error'
          ensure
            raised.fulfill(nil)
          end
        })

        navigation = Concurrent::Promises.future { page.goto(server_empty_page) }
        started.value!
        unroute = Concurrent::Promises.future { target.unroute_all(behavior: 'ignoreErrors') }
        begin
          expect(unroute.wait(5)).to be(true)
          unroute.value!
        ensure
          barrier.fulfill(nil)
        end
        raised.value!
        # Navigation can fail after interception is disabled.
        navigation.wait
        expect(second_handler_called).to be(false)
      end
    end

    it "#{scope}.unrouteAll should return inside the last allowed route invocation" do
      with_page do |page|
        target = scope == 'page' ? page : page.context
        unrouted = Concurrent::Promises.resolvable_future
        target.route('**/empty.html', -> (route, _) {
          route.fulfill(body: 'mocked')
          target.unroute_all(behavior: 'wait')
          unrouted.fulfill(nil)
        }, times: 1)

        response = page.goto(server_empty_page)
        expect(response.text).to eq('mocked')
        expect(unrouted.wait(5)).to be(true)
      end
    end

    it "#{scope}.route should honor times while a matching request is still in flight" do
      sinatra.get('/a') { 'real' }
      sinatra.get('/b') { 'real' }
      with_page do |page|
        target = scope == 'page' ? page : page.context
        page.goto(server_empty_page)
        started = Concurrent::Promises.resolvable_future
        barrier = Concurrent::Promises.resolvable_future
        target.route('**/*', -> (route, request) {
          if request.url.end_with?('/a')
            started.fulfill(nil)
            barrier.value!
          end
          route.fulfill(body: 'mocked')
        }, times: 1)

        first = Concurrent::Promises.future do
          page.evaluate("async () => (await fetch('/a')).text()")
        end
        begin
          expect(started.wait(5)).to be(true)
          second = page.evaluate("async () => (await fetch('/b')).text()")
        ensure
          barrier.fulfill(nil)
        end
        expect([first.value!, second]).to eq(['mocked', 'real'])
      end
    end

    it "should not continue requests in flight (#{scope})" do
      with_page do |page|
        target = scope == 'page' ? page : page.context
        page.goto(server_empty_page)
        started = Concurrent::AtomicFixnum.new
        both_started = Concurrent::Promises.resolvable_future
        target.route('**/*', -> (route, request) {
          both_started.fulfill(nil) if started.increment == 2
          both_started.value!
          sleep(request.url.end_with?('/a') ? 0.1 : 1)
          route.fulfill(response: route.fetch, body: 'mocked')
        })

        fetch = Concurrent::Promises.future do
          page.evaluate("() => Promise.all(['/a', '/b'].map(async path => (await fetch(path)).text()))")
        end
        both_started.value!
        target.unroute_all(behavior: 'wait')
        expect(fetch.value!).to eq(['mocked', 'mocked'])
      end
    end
  end
end
