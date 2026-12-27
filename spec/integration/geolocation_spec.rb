require 'spec_helper'

# https://github.com/microsoft/playwright/blob/main/tests/library/geolocation.spec.ts
RSpec.describe 'geolocation', sinatra: true do
  it 'GE-007 should use context options' do
    location = { longitude: 10, latitude: 10 }
    with_page(geolocation: location, permissions: ['geolocation']) do |page|
      page.goto(server_empty_page)
      get_location = <<~JS
        () => new Promise((resolve, reject) => navigator.geolocation.getCurrentPosition(position => {
          resolve({ latitude: position.coords.latitude, longitude: position.coords.longitude });
        }, error => reject(new Error(error.message)), { timeout: 5000 }))
      JS
      expect(page.evaluate(get_location)).to eq('latitude' => 10, 'longitude' => 10)
      page.evaluate(<<~JS, arg: "#{server_cross_process_prefix}/empty.html")
        async url => {
          const iframe = document.createElement('iframe');
          iframe.allow = 'geolocation';
          iframe.src = url;
          document.body.appendChild(iframe);
          await new Promise(resolve => iframe.onload = resolve);
        }
      JS
      expect(page.frames[1].evaluate(get_location)).to eq('latitude' => 10, 'longitude' => 10)
      page.context.set_geolocation({ latitude: 20, longitude: 20 })
      expect(page.frames[1].evaluate(get_location)).to eq('latitude' => 20, 'longitude' => 20)
      page.locator('iframe').evaluate('iframe => iframe.remove()')
      expect(page.evaluate(get_location)).to eq('latitude' => 20, 'longitude' => 20)
    end
  end
end
