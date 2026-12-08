# frozen_string_literal: true

require 'spec_helper'

describe GetaroundUtils::Ougai::JsonFormatter do
  subject { described_class.new }

  describe '#_call' do
    it 'correctly formats a string' do
      expect(subject._call('INFO', nil, nil, msg: 'string'))
        .to eq(%{{"severity":"INFO","caption":"string"}\n})
    end

    it 'correctly formats a payload' do
      expect(subject._call('INFO', nil, nil, msg: 'string', key: :value))
        .to eq(%{{"severity":"INFO","caption":"string","key":"value"}\n})
    end

    it 'ignore empty messages' do
      expect(subject._call('INFO', nil, nil, msg: 'No message', key: :value))
        .to eq(%{{"severity":"INFO","key":"value"}\n})
    end

    it 'includes the time of the log, in epoch milliseconds' do
      expect(subject._call('INFO', Time.at(1_765_000_000, 123_456, :usec).utc, nil, msg: 'string'))
        .to eq(%{{"timestamp":1765000000123,"severity":"INFO","caption":"string"}\n})
    end

    it 'include appname when provided' do
      expect(subject._call('INFO', nil, 'appname', msg: 'string', key: :value))
        .to eq(%{{"severity":"INFO","progname":"appname","caption":"string","key":"value"}\n})
    end
  end
end
