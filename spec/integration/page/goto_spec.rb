require 'spec_helper'

# https://github.com/microsoft/playwright/blob/main/tests/page/page-goto.spec.ts
RSpec.describe 'page-goto' do
  it 'NA-097 should navigate while a new service worker takes over', sinatra: true do
    skip 'https://issues.chromium.org/issues/589233823' if chromium?

    version = 0
    sinatra.get('/sw.js') do
      content_type 'text/javascript'
      version += 1
      <<~JS
        // version #{version}
        let release;
        self.addEventListener('install', () => self.skipWaiting());
        self.addEventListener('fetch', event => event.respondWith(fetch(event.request)));
        self.addEventListener('message', event => {
          if (event.data === 'hold') {
            event.waitUntil(new Promise(f => release = f));
            return;
          }
          const end = Date.now() + 500;
          while (Date.now() < end) {}
          release();
        });
      JS
    end
    with_page do |page|
      page.goto(server_empty_page)
      registration = page.evaluate_handle(<<~JS)
        async () => {
          await navigator.serviceWorker.register('/sw.js');
          const registration = await navigator.serviceWorker.ready;
          registration.active.postMessage('hold');
          return registration;
        }
      JS
      registration.evaluate('r => r.update()')
      page.wait_for_function('r => r.waiting', arg: registration, timeout: 5000)
      registration.evaluate("r => r.active.postMessage('release')")
      page.goto("#{server_prefix}/title.html")
      expect(page.title).to eq('Woof-Woof')
    end
  end
end
