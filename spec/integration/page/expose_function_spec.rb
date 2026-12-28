require 'spec_helper'

# https://github.com/microsoft/playwright/blob/main/tests/page/page-expose-function.spec.ts
RSpec.describe 'page-expose-function' do
  it 'EF-029 should not crash when the page closes during exposeBinding' do
    with_page do |page|
      exposed = Concurrent::Promises.future { page.expose_binding('foo', ->(*) {}) }
      begin
        page.evaluate('() => window.close()')
      rescue Playwright::TargetClosedError
        # Evaluation can be interrupted by the close.
      end
      exposed.wait
      if exposed.rejected?
        expect(exposed.reason.message).to include('Target page, context or browser has been closed')
      end
    end
  end
end
