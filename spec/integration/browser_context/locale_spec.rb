require 'spec_helper'

# https://github.com/microsoft/playwright/blob/main/tests/library/browsercontext-locale.spec.ts
RSpec.describe 'browsercontext-locale', sinatra: true do
  # WebKit on macOS 15 and newer reduces languages like Safari.
  def reduced_language?
    webkit? && RUBY_PLATFORM.include?('darwin') && `sw_vers -productVersion`.to_i >= 15
  end

  def accept_language_for(path)
    header = Queue.new
    sinatra.get(path) do
      header << request.env['HTTP_ACCEPT_LANGUAGE']
      ''
    end
    header
  end

  it 'LC-001 should affect accept-language header' do
    header = accept_language_for('/empty.html')
    with_page(locale: 'fr-CH') do |page|
      page.goto(server_empty_page)
      expect(header.pop[0, 5]).to eq(reduced_language? ? 'fr-FR' : 'fr-CH')
    end
  end

  it 'LC-010 should propagate locale to workers' do
    header = accept_language_for('/title.html')
    with_page(locale: 'ru-RU') do |page|
      page.goto(server_empty_page)
      messages = Queue.new
      page.on('console', ->(msg) { messages << msg.text if msg.text.start_with?('locale:', 'languages:') })
      page.evaluate(<<~JS, arg: "#{server_prefix}/title.html")
        url => new Worker(URL.createObjectURL(new Blob([`
          console.log("locale:" + Intl.NumberFormat().resolvedOptions().locale);
          console.log("languages:" + navigator.languages);
          fetch(${JSON.stringify(url)});
        `], { type: 'application/javascript' })))
      JS
      Timeout.timeout(5) do
        if webkit?
          expect(messages.pop).to include('locale:ru')
          expect(messages.pop).to include('languages:ru')
        else
          expect(messages.pop).to eq('locale:ru-RU')
          expect(messages.pop).to eq('languages:ru-RU')
        end
        expect(header.pop).to(reduced_language? ? eq('ru') : include('ru-RU'))
      end
    end
  end
end
