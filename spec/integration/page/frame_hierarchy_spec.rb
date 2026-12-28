require 'spec_helper'

# https://github.com/microsoft/playwright/blob/main/tests/page/frame-hierarchy.spec.ts
RSpec.describe 'frame-hierarchy' do
  it 'FR-029 should detach child frames on navigation', sinatra: true do
    child = "#{server_cross_process_prefix}/navigating-child.html"
    { '/redirect1.html' => '/redirect2.html', '/redirect2.html' => '/empty.html' }.each do |path, dest|
      target = server_prefix + dest
      sinatra.get(path) do
        <<~HTML
          <script>addEventListener('message', () => location.href = '#{target}', { once: true });</script>
          <iframe src="#{child}"></iframe>
        HTML
      end
    end
    sinatra.get('/navigating-child.html') do
      <<~HTML
        <iframe src="/frames/frame.html"></iframe>
        <script>
          parent.postMessage('redirect', '*');
          location.href = '/frames/two-frames.html';
        </script>
      HTML
    end
    with_page do |page|
      page.goto("#{server_prefix}/redirect1.html", waitUntil: 'commit')
      page.wait_for_url(server_empty_page)
      expect(page.frames).to eq([page.main_frame])
      expect(page.locator('iframe').count).to eq(0)
    end
  end
end
