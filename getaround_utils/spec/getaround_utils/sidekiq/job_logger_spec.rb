# frozen_string_literal: true

require 'spec_helper'
require 'sidekiq'
require 'getaround_utils/sidekiq/job_logger'

describe GetaroundUtils::Sidekiq::JobLogger do
  let(:instance) { described_class.new(Sidekiq::Config.new) }
  let(:started_at) { Time.utc(2021, 6, 1, 20, 0) }
  let(:item) do
    {
      'class' => 'DummyJob',
      'queue' => 'other',
      'args' => [1, { 'foo' => 'bar' }],
      'retry_count' => 1,
      'retry' => false,
      'jid' => 'abcd1234',
    }
  end
  let(:status_params) do
    {
      job_uuid: 'abcd1234',
      job_name: 'DummyJob',
      job_queue: 'default',
      job_retry: false,
      job_retry_count: 1,
      job_attempt: 3,
      job_tid: a_kind_of(String),
      job_pid: Process.pid,
      job_hostname: Socket.gethostname,
      job_process: described_class::PROCESS_NONCE,
      job_log_version: 2,
      job_started_at: started_at,
    }
  end
  let(:ended_params) { { job_stopped_at: started_at + 600, job_running_for: 600.0 } }

  before do
    allow(instance).to receive_messages(now: started_at)
    allow(instance).to receive(:monotonic).and_return(1000.0, 1600.0)
    allow(instance).to receive(:loggable_log)
  end

  it "logs the args once, on their own line, and the status updates without args" do
    instance.call(item, 'default') { nil }

    expect(instance).to have_received(:loggable_log).with(
      :info, 'Sidekiq job args', { job_uuid: 'abcd1234', job_name: 'DummyJob', job_args: [1, { 'foo' => 'bar' }] }
    ).once.ordered
    expect(instance).to have_received(:loggable_log).with(
      :info, 'Sidekiq job status update', { job_status: 'start', **status_params }
    ).once.ordered
    expect(instance).to have_received(:loggable_log).with(
      :info, 'Sidekiq job status update', { job_status: 'done', **status_params, **ended_params }
    ).once.ordered
  end

  it "counts the first run as attempt 1" do
    instance.call(item.except('retry_count'), 'default') { nil }

    expect(instance).to have_received(:loggable_log).with(
      :info, 'Sidekiq job status update', hash_including(job_status: 'start', job_retry_count: nil, job_attempt: 1)
    )
  end

  it "logs the wrapped class and the batch id when present" do
    instance.call(item.merge('wrapped' => 'SomeMailerJob', 'bid' => 'batch123'), 'default') { nil }

    expect(instance).to have_received(:loggable_log).with(
      :info, 'Sidekiq job status update',
      { job_status: 'start', **status_params, job_wrapped: 'SomeMailerJob', job_bid: 'batch123' }
    )
  end

  it "logs the queue wait to the millisecond (Sidekiq 8 timestamps are epoch milliseconds)" do
    enqueued_ms = (started_at.to_r * 1000).to_i - 1_250
    instance.call(item.merge('created_at' => enqueued_ms - 500, 'enqueued_at' => enqueued_ms), 'default') { nil }

    expect(instance).to have_received(:loggable_log).with(
      :info, 'Sidekiq job status update',
      hash_including(
        job_status: 'start',
        job_created_at: Time.at(Rational(enqueued_ms - 500, 1000)).utc,
        job_enqueued_at: Time.at(Rational(enqueued_ms, 1000)).utc,
        job_enqueued_for: be_within(1e-6).of(1.25)
      )
    )
  end

  it "logs a short error on failure and re-raises" do
    expect { instance.call(item, 'default') { raise ArgumentError, 'x' * 500 } }.to raise_error(ArgumentError)

    expect(instance).to have_received(:loggable_log).with(
      :info, 'Sidekiq job status update',
      {
        job_status: 'failed', **status_params, **ended_params,
        job_error_class: 'ArgumentError', job_error_message: "#{'x' * 197}...",
      }
    )
  end

  it "logs the job's error, not the retrier's wrapper, when a retry is scheduled" do
    expect do
      instance.call(item, 'default') do
        raise KeyError, 'key not found'
      rescue KeyError
        raise Sidekiq::JobRetry::Handled
      end
    end.to raise_error(Sidekiq::JobRetry::Handled)

    expect(instance).to have_received(:loggable_log).with(
      :info, 'Sidekiq job status update',
      hash_including(job_status: 'failed', job_error_class: 'KeyError', job_error_message: 'key not found')
    )
  end

  it "logs a job still running at shutdown as interrupted" do
    expect { instance.call(item, 'default') { raise Sidekiq::Shutdown } }.to raise_error(Sidekiq::Shutdown)

    expect(instance).to have_received(:loggable_log).with(
      :info, 'Sidekiq job status update', { job_status: 'interrupted', **status_params, **ended_params }
    )
  end

  it "logs nothing with skip_default_job_logging" do
    skipping = described_class.new(Sidekiq::Config.new.tap { |config| config[:skip_default_job_logging] = true })
    allow(skipping).to receive(:loggable_log)

    expect { |block| skipping.call(item, 'default', &block) }.to yield_control
    expect(skipping).not_to have_received(:loggable_log)
  end

  it "logs to Sidekiq's logger" do
    config = Sidekiq::Config.new
    expect(described_class.new(config).loggable_logger).to be(config.logger)
  end
end
