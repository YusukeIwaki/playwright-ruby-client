require 'spec_helper'

RSpec.describe Playwright::Waiter do
  let(:channel) {
    Class.new {
      def async_send_message_to_server(method, params)
      end
    }.new
  }
  let(:channel_owner) { Struct.new(:channel).new(channel) }
  let(:waiter) { Playwright::Waiter.new(channel_owner, wait_name: 'waiter_spec') }

  # Rejecting reads the error message, so this error completes the wait halfway through,
  # like another thread can.
  let(:error_completing_the_wait) {
    waiter_to_complete = waiter
    Class.new(StandardError) {
      define_method(:message) do
        waiter_to_complete.force_fulfill(:done)
        'closed'
      end
    }.new
  }

  it 'keeps the result when the wait completes while it is being rejected' do
    waiter.force_reject(error_completing_the_wait)
    expect(waiter.result.value!).to eq(:done)
  end
end
