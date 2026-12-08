# frozen_string_literal: true

require 'securerandom'
require 'socket'
require 'sidekiq/job_logger'
require 'sidekiq/job_retry'
require 'getaround_utils/mixins/loggable'

module GetaroundUtils; end

module GetaroundUtils::Sidekiq; end

# Structured Sidekiq job logs: one "Sidekiq job args" line, then one "Sidekiq job status update" line when the job
# starts and one when it ends (done, failed, or interrupted by a shutdown), with the job's timings and identity.
#
#   Sidekiq.default_configuration[:job_logger] = GetaroundUtils::Sidekiq::JobLogger
class GetaroundUtils::Sidekiq::JobLogger < Sidekiq::JobLogger
  include GetaroundUtils::Mixins::Loggable

  ARGS_CAPTION = 'Sidekiq job args'
  STATUS_CAPTION = 'Sidekiq job status update'
  LOG_VERSION = 2 # 1: Drivy::Sidekiq::Logging in drivy-rails, which had no job_log_version
  ERROR_MESSAGE_MAX_LENGTH = 200

  # Tells this process apart from an earlier one with the same hostname and pid (a restarted container).
  PROCESS_NONCE = SecureRandom.hex(6)

  # Sidekiq's logger, for GetaroundUtils::Mixins::Loggable.
  attr_reader :logger

  def call(item, queue)
    return yield if @skip

    started_at = now.to_f
    started = monotonic
    log_args(item)
    log_status('start', item, queue, started_at)
    yield
    log_status('done', item, queue, started_at, running_for: monotonic - started)
  rescue Sidekiq::Shutdown
    # Not a StandardError: Sidekiq raises it in the jobs still running after the shutdown timeout, then requeues them.
    log_status('interrupted', item, queue, started_at, running_for: monotonic - started)
    raise
  rescue StandardError => e
    log_status('failed', item, queue, started_at, running_for: monotonic - started, error: e)
    raise
  end

  private

  def now
    Time.now.utc
  end

  def monotonic
    ::Process.clock_gettime(::Process::CLOCK_MONOTONIC)
  end

  # Same thread id as Sidekiq's own logs and Web UI.
  def tid
    Thread.current['sidekiq_tid'] ||= (Thread.current.object_id ^ ::Process.pid).to_s(36)
  end

  def log_args(item)
    loggable_log(:info, ARGS_CAPTION, { job_uuid: item['jid'], job_name: item['class'], job_args: item['args'] })
  end

  def log_status(status, item, queue, started_at, running_for: nil, error: nil)
    params = {
      job_status: status,
      job_name: item['class'],
      job_queue: queue,
      job_uuid: item['jid'],
      job_retry_count: item['retry_count'],
      job_attempt: item['retry_count'] ? item['retry_count'] + 2 : 1,
      job_retry: item['retry'],
      job_tid: tid,
      job_pid: ::Process.pid,
      job_hostname: hostname,
      job_process: PROCESS_NONCE,
      job_log_version: LOG_VERSION,
    }
    params[:job_wrapped] = item['wrapped'] if item['wrapped']
    params[:job_bid] = item['bid'] if item['bid']

    params[:job_started_at] = Time.at(started_at).utc
    params[:job_created_at] = Time.at(item['created_at'] / 1000.0).utc if item['created_at']
    if item['enqueued_at']
      enqueued_at = item['enqueued_at'] / 1000.0 # epoch milliseconds since Sidekiq 8
      params[:job_enqueued_at] = Time.at(enqueued_at).utc
      params[:job_enqueued_for] = started_at - enqueued_at
    end

    if running_for
      params[:job_stopped_at] = Time.at(started_at + running_for).utc
      params[:job_running_for] = running_for
    end

    if error
      error = original_error(error)
      params[:job_error_class] = error.class.name
      params[:job_error_message] = truncate(error.message.to_s)
    end

    loggable_log(:info, STATUS_CAPTION, params)
  end

  def hostname
    @hostname ||= Socket.gethostname
  end

  # When a retry is scheduled, Sidekiq wraps the job's error in Sidekiq::JobRetry::Handled.
  def original_error(error)
    (error.is_a?(Sidekiq::JobRetry::Handled) && error.cause) || error
  end

  def truncate(message)
    return message if message.length <= ERROR_MESSAGE_MAX_LENGTH

    "#{message[0, ERROR_MESSAGE_MAX_LENGTH - 3]}..."
  end
end
