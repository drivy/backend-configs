## [0.5.2] 2026-12-08

### Fixed

- `GetaroundUtils::Railties::Ougai`: no more `"sidekiq":{}` on logs outside Sidekiq jobs. Sidekiq leaves an empty context
  on any thread that touched it (web requests included, ~20% of all log lines); only a non-empty one is logged now.

## [0.5.1] 2026-12-08

### Changed

- `GetaroundUtils::Ougai::JsonFormatter`: no longer writes `timestamp` (added in 0.5.0). The container runtime already
  timestamps each line when it reaches stdout, so it added log volume for no real precision.

## [0.5.0] 2026-12-08

### Added

- `GetaroundUtils::Sidekiq::JobLogger`: structured Sidekiq job logs (args, start, and done / failed / interrupted), from
  drivy-rails' `Drivy::Sidekiq::Logging`, with the same captions and fields, plus `job_attempt`, `job_hostname`,
  `job_process` and `job_log_version`. Also fixed on the way: the queue wait to the millisecond (Sidekiq 8 times are
  epoch milliseconds), the run time on a monotonic clock, `job_stopped_at` in UTC, and jobs interrupted by a shutdown
  logged as `interrupted`.
    ```ruby
    require 'getaround_utils/sidekiq/job_logger'
    Sidekiq.default_configuration[:job_logger] = GetaroundUtils::Sidekiq::JobLogger
    ```

### Changed

- `GetaroundUtils::Ougai::JsonFormatter`: adds `timestamp`, the time of the log in epoch milliseconds, which New Relic
  uses as the log's time instead of when it read the line.

## [0.4.0] 2026-11-23

### Breaking Changes

- Require Ruby >= 4.0

### Added

- `GetaroundUtils::Utils::HealthCheckFile#refresh`: update the file modification time, without recreating it ([#506](https://github.com/drivy/backend-configs/pull/506))
    ```ruby
    Sidekiq.configure_server do |config|
      config.on(:beat) { SIDEKIQ_HEALTH_FILE.refresh }
    end
    ```
- `GetaroundUtils::Railties::ExposedHosts`: declares the external and internal hosts of an application and provides the `internal_routes`, `host_defaults` and `host_constraints` routing helpers ([#492](https://github.com/drivy/backend-configs/pull/492))
    ```ruby
    # config/application.rb
    require 'getaround_utils/railties/exposed_hosts'
    # ...
    config.hosts += config.exposed_hosts.hosts
    ```
    ```yaml
    # config/exposed_hosts.yml
    production:
      hosts:
        - { host: app.example.com, exposure: internal }
        - { host: www.example.com, exposure: external }
    ```
    ```ruby
    # config/routes.rb
    internal_routes { get '/admin', to: 'admin#index' }
    host_defaults(:external) { post '/webhooks/github', to: 'webhooks#github' }
    host_constraints(:external) { get '/signup', to: 'signups#new' }
    ```

### Changed

- Update Ruby to 4.0.6
- Update dependencies

## [0.3.5] 2026-07-07

### Fixed

- `GetaroundUtils::Utils::HandleError`: notify Bugsnag only when `BUGSNAG_API_KEY` is configured, otherwise log.

### Added

- `GetaroundUtils::Utils::HealthCheckFile` ([#481](https://github.com/drivy/backend-configs/pull/481))
    ```ruby
    SIDEKIQ_HEALTH_FILE = GetaroundUtils::Utils::HealthCheckFile.new('sidekiq')
    Sidekiq.configure_server do |config|
      config.on(:startup) { SIDEKIQ_HEALTH_FILE.create }
      config.on(:shutdown) { SIDEKIQ_HEALTH_FILE.delete }
    end
    ```

## [0.3.4] 2026-02-27

### Breaking Changes

- `GetaroundUtils::Utils::ConfigUrl.from_env` ([#460](https://github.com/drivy/backend-configs/pull/460))
  - Add `_USERNAME` variable support
  - Make sub variables overriding base url segments
  ```dotenv
  TEST_URL="whatever://foo:my-pwd@localhost:666/test"
  TEST_USERNAME="bar"
  TEST_PASSWORD="new-pwd"
  ```
  ```ruby
  # BEFORE (<= 0.3.3)
  GetaroundUtils::Utils::ConfigUrl.from_env('TEST')
  # => <URI::Generic whatever://foo:my-pwd@localhost:666/test>
    
  # AFTER (> 0.3.3)
  GetaroundUtils::Utils::ConfigUrl.from_env('TEST')
  # => <URI::Generic whatever://bar:new-pwd@localhost:666/test>
  ```

## [0.3.3] 2026-02-27
- `GetaroundUtils::I18nBackend::FlatKeys` should be a module

## [0.3.2] 2026-02-27 - YANKED
- Add `GetaroundUtils::I18nBackend::FlatKeys` an I18n backend that supports flatten keys

## [0.3.1] 2026-02-18
- In `GetaroundUtils::Engines::Health` ignore Heroku, add ArgoCD

## [0.3.0] 2026-01-22
- Update Ruby to 4.0.1
- Update dependencies

## [0.2.38] 2025-11-19

### Added

- `GetaroundUtils::Utils::HandleError` ([#433](https://github.com/drivy/backend-configs/pull/433))
    ```ruby
    module MyApp::Errors
      def self.handle(error, **)
        GetaroundUtils::Utils::HandleError.notify_of(error, **) do |report|
          report.grouping_hash = 'hello-world' # Bugsnag example
        end
      end
    end
    ```
- `GetaroundUtils::Utils::ConfigUrl` ([#432](https://github.com/drivy/backend-configs/pull/432))
    ```ruby
    # FOO_URL="redis://foo@localhost:666/10"
    # FOO_PASSWORD="added-pwd"
    # BAR_URL="whatever://bar:used-pwd@localhost:666/42"
    # BAR_PASSWORD="not-used-pwd"
    # ENV_TEST_NUMBER=1

    GetaroundUtils::Utils::ConfigUrl
      .from_env('FOO')
      .tap { |uri| uri.path += ENV['ENV_TEST_NUMBER'] }
    # => <URI::Generic redis://foo:added-pwd@localhost:666/101>
    GetaroundUtils::Utils::ConfigUrl.from_env('BAR').to_s
    # => "whatever://bar:used-pwd@localhost:666/42"
    GetaroundUtils::Utils::ConfigUrl.from_env('UNKNOWN')
    # => KeyError: key not found "UNKNOWN_URL"
    GetaroundUtils::Utils::ConfigUrl.from_env('UNKNOWN', 'mysql://localhost/test')
    # => <URI::Generic mysql://localhost/test>
    GetaroundUtils::Utils::ConfigUrl.from_env('UNKNOWN') { GetaroundUtils::Utils::ConfigUrl.from_env('BAZ') }
    # => KeyError: key not found "BAZ_URL"
    ```
