# frozen_string_literal: true

require 'ougai'
require 'json'

module GetaroundUtils; end

module GetaroundUtils::Ougai; end

class GetaroundUtils::Ougai::JsonFormatter < Ougai::Formatters::Base
  # timestamp: when the line was logged, in epoch milliseconds (log shippers and New Relic otherwise use the time
  # they read it).
  def _call(severity, time, progname, data)
    message = data.delete(:msg)
    data = { caption: message }.merge(data) \
      unless message == 'No message'

    timestamp = (time.to_r * 1000).to_i if time
    payload = { timestamp:, severity:, progname: }.merge(data).compact
    "#{JSON.dump(payload)}\n"
  end
end
